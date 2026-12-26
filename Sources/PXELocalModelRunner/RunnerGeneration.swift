import Darwin
import Foundation
import PXECore
import llama

private let quietModelLog: @convention(c) (ggml_log_level, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = { _, _, _ in }
private let loadingProgress: @convention(c) (Float, UnsafeMutableRawPointer?) -> Bool = { _, pointer in
    guard let pointer else { return false }
    return !Unmanaged<LocalRunnerControl>.fromOpaque(pointer).takeUnretainedValue().shouldAbort
}
private let abortPrediction: @convention(c) (UnsafeMutableRawPointer?) -> Bool = { pointer in
    guard let pointer else { return true }
    return Unmanaged<LocalRunnerControl>.fromOpaque(pointer).takeUnretainedValue().shouldAbort
}

enum LocalRunnerGeneration {
    /// All allocation, prediction and destruction occur on this child main
    /// thread. No raw prompt/model log or arbitrary path crosses the protocol.
    static func generate(
        request: LocalModelRunnerRequest,
        control: LocalRunnerControl,
        onInvoking: () throws -> Void
    ) throws -> String {
        try request.validate()
        try control.check()
        llama_log_set(quietModelLog, nil)
        ggml_log_set(quietModelLog, nil)
        let access = try LocalRunnerBundleAccess()
        let descriptor = try access.openModel()
        let modelSeal = try access.verifyModel(descriptor, control: control)
        try access.verifyOwnedRuntime(control: control)
        let fileDescriptor = dup(descriptor)
        guard fileDescriptor >= 0 else { throw LocalRunnerFailure.unavailable }
        guard let modelFile = fdopen(fileDescriptor, "rb") else {
            close(fileDescriptor)
            throw LocalRunnerFailure.unavailable
        }
        defer { fclose(modelFile) }
        llama_backend_init()
        // No dynamic ggml_backend_load_all scan: the pinned framework already
        // embeds the approved CPU/Metal backends and its Metal library.
        defer { llama_backend_free() }
        var parameters = llama_model_default_params()
        #if arch(arm64)
        let useMetal = true
        #elseif arch(x86_64)
        let useMetal = false
        #else
        throw LocalRunnerFailure.incompatible
        #endif
        parameters.n_gpu_layers = useMetal ? -1 : 0
        parameters.load_mode = LLAMA_LOAD_MODE_MMAP
        parameters.lazy_mode = LLAMA_LAZY_MODE_OFF
        parameters.progress_callback = loadingProgress
        // Strong control lifetime spans all C calls and deferred destruction.
        let callbackData = Unmanaged.passUnretained(control).toOpaque()
        parameters.progress_callback_user_data = callbackData
        try control.check()
        try access.validateBindings()
        guard try LocalRunnerBundleAccess.Seal(descriptor) == modelSeal else { throw LocalRunnerFailure.unavailable }
        // Full, unbuffered correlated marker MUST succeed before any model load.
        try onInvoking()
        guard let model = llama_model_load_from_file_ptr(modelFile, parameters) else {
            try control.check()
            throw LocalRunnerFailure.generationFailed
        }
        defer { llama_model_free(model) }
        try control.check()
        try access.validateBindings()
        guard try LocalRunnerBundleAccess.Seal(descriptor) == modelSeal else { throw LocalRunnerFailure.unavailable }
        guard let vocabulary = llama_model_get_vocab(model) else { throw LocalRunnerFailure.incompatible }
        guard try tokenize("<|im_start|>", vocabulary: vocabulary, parseSpecial: true) == [151644],
              try tokenize("<|im_end|>", vocabulary: vocabulary, parseSpecial: true) == [151645],
              try tokenize(LocalModelRunnerContract.framingSuffix, vocabulary: vocabulary, parseSpecial: true)
                == LocalModelRunnerContract.suffixTokenIDs else { throw LocalRunnerFailure.incompatible }
        let prefix = try tokenize(LocalModelRunnerContract.framingPrefix, vocabulary: vocabulary, parseSpecial: true)
        let evidence = try tokenize(request.evidenceJSON, vocabulary: vocabulary, parseSpecial: false)
        guard evidence.allSatisfy({ $0 < 151643 || $0 > 151659 }) else { throw LocalRunnerFailure.invalidRequest }
        var prompt = prefix + evidence + LocalModelRunnerContract.suffixTokenIDs
        guard prompt.count + request.maximumNewTokens <= LocalModelRunnerContract.contextTokens else {
            throw LocalRunnerFailure.invalidRequest
        }
        var contextParameters = llama_context_default_params()
        contextParameters.n_ctx = UInt32(LocalModelRunnerContract.contextTokens)
        contextParameters.n_batch = UInt32(LocalModelRunnerContract.contextTokens)
        contextParameters.n_ubatch = 256
        contextParameters.n_seq_max = 1
        contextParameters.n_threads = 4
        contextParameters.n_threads_batch = 4
        contextParameters.offload_kqv = useMetal
        contextParameters.op_offload = useMetal
        contextParameters.abort_callback = abortPrediction
        contextParameters.abort_callback_data = callbackData
        guard let context = llama_init_from_model(model, contextParameters) else { throw LocalRunnerFailure.generationFailed }
        defer { llama_free(context) }
        guard prompt.count + request.maximumNewTokens <= Int(llama_n_ctx(context)) else {
            throw LocalRunnerFailure.invalidRequest
        }
        guard let sampler = llama_sampler_chain_init(llama_sampler_chain_default_params()) else {
            throw LocalRunnerFailure.generationFailed
        }
        defer { llama_sampler_free(sampler) }
        func add(_ component: UnsafeMutablePointer<llama_sampler>?) throws {
            guard let component else { throw LocalRunnerFailure.generationFailed }
            llama_sampler_chain_add(sampler, component)
        }
        let grammar = LocalModelRunnerContract.outputGrammar.withCString {
            llama_sampler_init_grammar(vocabulary, $0, "root")
        }
        try add(grammar)
        guard let penalties = llama_sampler_init_penalties(
            llama_vocab_n_tokens(vocabulary), LocalModelRunnerContract.samplingPenaltyLastTokens,
            LocalModelRunnerContract.samplingRepeatPenalty, LocalModelRunnerContract.samplingFrequencyPenalty,
            LocalModelRunnerContract.samplingPresencePenalty
        ) else { throw LocalRunnerFailure.generationFailed }
        llama_sampler_chain_add(sampler, penalties)
        try add(llama_sampler_init_top_k(LocalModelRunnerContract.samplingTopK))
        try add(llama_sampler_init_top_p(LocalModelRunnerContract.samplingTopP, LocalModelRunnerContract.samplingMinimumKeep))
        try add(llama_sampler_init_temp(LocalModelRunnerContract.samplingTemperature))
        try add(llama_sampler_init_dist(LocalModelRunnerContract.samplingSeed))
        // Grammar starts at output, never at prompt. sample() itself accepts
        // generated tokens, so only prompt history is explicitly accepted here.
        for token in prompt { llama_sampler_accept(penalties, token) }
        try control.check()
        let promptStatus = prompt.withUnsafeMutableBufferPointer {
            llama_decode(context, llama_batch_get_one($0.baseAddress, Int32($0.count)))
        }
        try control.check()
        guard promptStatus == 0 else { throw LocalRunnerFailure.generationFailed }
        var output = Data()
        for index in 0..<request.maximumNewTokens {
            try control.check()
            let token = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocabulary, token) { break }
            guard token >= 0, token < llama_vocab_n_tokens(vocabulary) else { throw LocalRunnerFailure.generationFailed }
            var piece = [CChar](repeating: 0, count: LocalModelRunnerContract.maximumResponseUTF8Bytes)
            let length = piece.withUnsafeMutableBufferPointer {
                llama_token_to_piece(vocabulary, token, $0.baseAddress, Int32($0.count), 0, false)
            }
            guard length >= 0, length <= piece.count,
                  output.count + Int(length) <= LocalModelRunnerContract.maximumResponseUTF8Bytes else {
                throw LocalRunnerFailure.generationFailed
            }
            output.append(contentsOf: piece.prefix(Int(length)).map { UInt8(bitPattern: $0) })
            if index + 1 == request.maximumNewTokens { break }
            try control.check()
            var next = token
            let status = withUnsafeMutablePointer(to: &next) {
                llama_decode(context, llama_batch_get_one($0, 1))
            }
            try control.check()
            guard status == 0 else { throw LocalRunnerFailure.generationFailed }
        }
        try control.check()
        try access.validateBindings()
        guard try LocalRunnerBundleAccess.Seal(descriptor) == modelSeal,
              let response = String(data: output, encoding: .utf8), !response.isEmpty else {
            throw LocalRunnerFailure.generationFailed
        }
        // Defers finish synchronously before the caller emits its terminal frame.
        // Invalid/truncated JSON is rejected by the parent classifier, not repaired.
        return response
    }

    private static func tokenize(
        _ text: String, vocabulary: OpaquePointer, parseSpecial: Bool
    ) throws -> [llama_token] {
        var tokens = [llama_token](repeating: 0, count: LocalModelRunnerContract.contextTokens)
        let count = text.withCString { pointer in
            tokens.withUnsafeMutableBufferPointer {
                llama_tokenize(vocabulary, pointer, Int32(text.utf8.count), $0.baseAddress, Int32($0.count), false, parseSpecial)
            }
        }
        guard count > 0, count <= tokens.count else { throw LocalRunnerFailure.invalidRequest }
        return Array(tokens.prefix(Int(count)))
    }
}
