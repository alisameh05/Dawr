import { MIN_PASSPHRASE_LENGTH, validatePassphrase } from "./crypto";

export interface HiddenPromptOptions {
  readonly stdin?: NodeJS.ReadStream | undefined;
  readonly writePrompt?: ((text: string) => void) | undefined;
  readonly promptLabel?: string | undefined;
  readonly confirm?: boolean | undefined;
}

type RawStream = NodeJS.ReadStream & {
  setRawMode?: (mode: boolean) => void;
};

function readLineHiddenTty(
  stdin: RawStream,
  writePrompt: (text: string) => void,
  label: string,
): Promise<string> {
  return new Promise((resolve, reject) => {
    const chars: string[] = [];
    const hadRawMode = typeof stdin.setRawMode === "function";

    const cleanup = () => {
      stdin.removeListener("data", onData);
      stdin.removeListener("error", onError);
      if (hadRawMode) {
        stdin.setRawMode?.(false);
      }
      stdin.pause();
    };

    const onError = (err: Error) => {
      cleanup();
      reject(err);
    };

    const onData = (chunk: Buffer | string) => {
      const text = typeof chunk === "string" ? chunk : chunk.toString("utf8");
      for (const ch of text) {
        if (ch === "\u0003") {
          writePrompt("\n");
          cleanup();
          reject(new Error("Passphrase prompt aborted."));
          return;
        }
        if (ch === "\r" || ch === "\n") {
          writePrompt("\n");
          const result = chars.join("");
          chars.fill("");
          cleanup();
          resolve(result);
          return;
        }
        if (ch === "\u007f" || ch === "\b") {
          chars.pop();
          continue;
        }
        if (ch === "\u0004") {
          writePrompt("\n");
          const result = chars.join("");
          chars.fill("");
          cleanup();
          resolve(result);
          return;
        }
        chars.push(ch);
      }
    };

    writePrompt(label);
    if (hadRawMode) {
      stdin.setRawMode?.(true);
    }
    stdin.resume();
    stdin.on("data", onData);
    stdin.on("error", onError);
  });
}

function readLineFromStream(stdin: NodeJS.ReadStream): Promise<string> {
  return new Promise((resolve, reject) => {
    const chunks: Buffer[] = [];
    let resolved = false;

    const cleanup = () => {
      stdin.removeListener("data", onData);
      stdin.removeListener("end", onEnd);
      stdin.removeListener("error", onError);
    };

    const finish = (raw: string) => {
      if (resolved) return;
      resolved = true;
      cleanup();
      const firstLine = raw.split(/\r?\n/, 1)[0] ?? "";
      resolve(firstLine);
    };

    const onData = (chunk: Buffer | string) => {
      const buf = typeof chunk === "string" ? Buffer.from(chunk, "utf8") : chunk;
      chunks.push(buf);
      const newlineIndex = buf.indexOf(0x0a);
      if (newlineIndex !== -1) {
        const combined = Buffer.concat(chunks).toString("utf8");
        finish(combined);
      }
    };

    const onEnd = () => {
      const combined = Buffer.concat(chunks).toString("utf8");
      finish(combined);
    };

    const onError = (err: Error) => {
      if (resolved) return;
      resolved = true;
      cleanup();
      reject(err);
    };

    stdin.resume();
    stdin.on("data", onData);
    stdin.on("end", onEnd);
    stdin.on("error", onError);
  });
}

/**
 * Reads an encryption passphrase via hidden interactive input without echoing secrets.
 */
export async function readHiddenPassphrase(
  options: HiddenPromptOptions = {},
): Promise<string> {
  const stdin = (options.stdin ?? process.stdin) as RawStream;
  const writePrompt =
    options.writePrompt ?? ((text: string) => process.stderr.write(text));
  const label =
    options.promptLabel ??
    `Enter encryption passphrase (min ${MIN_PASSPHRASE_LENGTH} chars): `;

  if (stdin.isTTY) {
    const first = await readLineHiddenTty(stdin, writePrompt, label);
    validatePassphrase(first);

    if (options.confirm !== false) {
      const second = await readLineHiddenTty(
        stdin,
        writePrompt,
        "Confirm encryption passphrase: ",
      );
      if (first !== second) {
        throw new Error("Encryption passphrases did not match.");
      }
    }

    return first;
  }

  const secret = await readLineFromStream(stdin);
  validatePassphrase(secret);
  return secret;
}
