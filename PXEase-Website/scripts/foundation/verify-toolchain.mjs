const expectedNode = "v26.8.1";
const expectedNpm = "12.0.2";

const npmUserAgent = process.env.npm_config_user_agent ?? "";
const npmVersion = npmUserAgent.match(/(?:^|\s)npm\/([^\s]+)/)?.[1];

if (process.version !== expectedNode) {
  throw new Error(`IPXEase requires Node ${expectedNode.slice(1)}; received ${process.version}.`);
}

if (npmVersion !== expectedNpm) {
  throw new Error(`IPXEase requires npm ${expectedNpm}; received ${npmVersion ?? "unknown"}.`);
}

console.log(`Toolchain verified: Node ${process.version}, npm ${npmVersion}.`);
