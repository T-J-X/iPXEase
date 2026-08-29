import { enforceLicensingServerOnly } from "./only";
enforceLicensingServerOnly();

export class LicensingBodyReadError extends Error {
  readonly code: "BODY_TOO_LARGE" | "BODY_ENCODING_INVALID" | "BODY_STREAM_FAILED" | "BODY_ABORTED";

  constructor(code: LicensingBodyReadError["code"]) {
    super("Licensing request body could not be read safely");
    this.name = "LicensingBodyReadError";
    this.code = code;
  }
}

export async function readBoundedBodyBytes(
  body: ReadableStream<Uint8Array> | null,
  maximumBytes: number,
  signal?: AbortSignal,
): Promise<Uint8Array> {
  if (!Number.isSafeInteger(maximumBytes) || maximumBytes < 0) {
    throw new TypeError("Invalid licensing body limit");
  }
  if (body === null) return new Uint8Array();

  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let totalBytes = 0;
  try {
    while (true) {
      // oxlint-disable-next-line no-await-in-loop -- A body stream must be consumed sequentially to enforce the byte cap.
      const item = await readNextBodyChunk(reader, signal);
      if (item.done) break;
      totalBytes += item.value.byteLength;
      if (totalBytes > maximumBytes) {
        try {
          // oxlint-disable-next-line no-await-in-loop -- Cancellation applies to the current sequential stream read.
          await reader.cancel();
        } catch {
          // The size decision is already final; cancellation is best effort.
        }
        throw new LicensingBodyReadError("BODY_TOO_LARGE");
      }
      chunks.push(item.value);
    }
  } catch (error) {
    if (error instanceof LicensingBodyReadError) throw error;
    throw new LicensingBodyReadError("BODY_STREAM_FAILED");
  } finally {
    try {
      reader.releaseLock();
    } catch {
      // An abort may race a pending read; cancellation owns final cleanup.
    }
  }

  const result = new Uint8Array(totalBytes);
  let offset = 0;
  for (const chunk of chunks) {
    result.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return result;
}

export async function readBoundedUtf8Body(
  body: ReadableStream<Uint8Array> | null,
  maximumBytes: number,
  signal?: AbortSignal,
): Promise<string> {
  const bytes = await readBoundedBodyBytes(body, maximumBytes, signal);
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    throw new LicensingBodyReadError("BODY_ENCODING_INVALID");
  }
}

function readNextBodyChunk(
  reader: ReadableStreamDefaultReader<Uint8Array>,
  signal?: AbortSignal,
): Promise<ReadableStreamReadResult<Uint8Array>> {
  if (signal === undefined) return reader.read();
  if (signal.aborted) {
    return Promise.reject(new LicensingBodyReadError("BODY_ABORTED"));
  }

  return new Promise((resolve, reject) => {
    const onAbort = () => {
      void reader.cancel().catch(() => undefined);
      reject(new LicensingBodyReadError("BODY_ABORTED"));
    };
    signal.addEventListener("abort", onAbort, { once: true });
    reader.read().then(
      (result) => {
        signal.removeEventListener("abort", onAbort);
        resolve(result);
      },
      (error: unknown) => {
        signal.removeEventListener("abort", onAbort);
        reject(error);
      },
    );
  });
}
