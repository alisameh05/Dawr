import {
  MIN_PASSPHRASE_LENGTH,
  validateDecryptionPassphrase,
  validatePassphrase,
} from "./crypto";

export interface HiddenPromptOptions {
  readonly stdin?: NodeJS.ReadStream | undefined;
  readonly writePrompt?: ((text: string) => void) | undefined;
  readonly promptLabel?: string | undefined;
  readonly confirm?: boolean | undefined;
  readonly validateLength?: boolean | undefined;
}

type RawStream = NodeJS.ReadStream & {
  setRawMode?: (mode: boolean) => void;
};

interface TtyReadState {
  trailingCr: boolean;
}

function readLineHiddenTty(
  stdin: RawStream,
  writePrompt: (text: string) => void,
  label: string,
  state: TtyReadState,
): Promise<string> {
  return new Promise((resolve, reject) => {
    const chars: string[] = [];
    const hadRawMode = typeof stdin.setRawMode === "function";
    let settled = false;

    const cleanup = () => {
      chars.fill("");
      stdin.removeListener("data", onData);
      stdin.removeListener("end", onEnd);
      stdin.removeListener("error", onError);
      if (hadRawMode) {
        stdin.setRawMode?.(false);
      }
      stdin.pause();
    };

    const settle = (fn: () => void) => {
      if (settled) return;
      settled = true;
      fn();
    };

    const onError = (err: Error) => {
      settle(() => {
        cleanup();
        reject(err);
      });
    };

    const onEnd = () => {
      settle(() => {
        const result = chars.join("");
        writePrompt("\n");
        cleanup();
        resolve(result);
      });
    };

    const onData = (chunk: Buffer | string) => {
      const text = typeof chunk === "string" ? chunk : chunk.toString("utf8");
      for (const ch of text) {
        if (state.trailingCr) {
          state.trailingCr = false;
          if (ch === "\n") {
            continue;
          }
        }
        if (ch === "\u0003") {
          settle(() => {
            writePrompt("\n");
            cleanup();
            reject(new Error("Passphrase prompt aborted."));
          });
          return;
        }
        if (ch === "\r" || ch === "\n" || ch === "\u0004") {
          if (ch === "\r") {
            state.trailingCr = true;
          }
          settle(() => {
            const result = chars.join("");
            writePrompt("\n");
            cleanup();
            resolve(result);
          });
          return;
        }
        if (ch === "\u007f" || ch === "\b") {
          chars.pop();
          continue;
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
    stdin.on("end", onEnd);
    stdin.on("error", onError);
  });
}

function readLineFromStream(stdin: NodeJS.ReadStream): Promise<string> {
  return new Promise((resolve, reject) => {
    const chunks: Buffer[] = [];
    let resolved = false;

    const zeroChunks = () => {
      for (const buf of chunks) {
        buf.fill(0);
      }
      chunks.length = 0;
    };

    const cleanup = () => {
      stdin.removeListener("data", onData);
      stdin.removeListener("end", onEnd);
      stdin.removeListener("error", onError);
    };

    const finish = () => {
      if (resolved) return;
      resolved = true;
      cleanup();
      const combinedBuffer = Buffer.concat(chunks);
      zeroChunks();
      try {
        const raw = combinedBuffer.toString("utf8");
        const firstLine = raw.split(/\r?\n/, 1)[0] ?? "";
        resolve(firstLine);
      } finally {
        combinedBuffer.fill(0);
      }
    };

    const onData = (chunk: Buffer | string) => {
      const buf =
        typeof chunk === "string" ? Buffer.from(chunk, "utf8") : Buffer.from(chunk);
      chunks.push(buf);
      if (buf.indexOf(0x0a) !== -1) {
        finish();
      }
    };

    const onEnd = () => {
      finish();
    };

    const onError = (err: Error) => {
      if (resolved) return;
      resolved = true;
      cleanup();
      zeroChunks();
      reject(err);
    };

    stdin.resume();
    stdin.on("data", onData);
    stdin.on("end", onEnd);
    stdin.on("error", onError);
  });
}

function applyPassphraseValidation(
  secret: string,
  shouldValidateLength: boolean,
): void {
  if (shouldValidateLength) {
    validatePassphrase(secret);
  } else {
    validateDecryptionPassphrase(secret);
  }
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

  const shouldValidateLength = options.validateLength !== false;

  if (stdin.isTTY) {
    const ttyState: TtyReadState = { trailingCr: false };
    const first = await readLineHiddenTty(stdin, writePrompt, label, ttyState);
    applyPassphraseValidation(first, shouldValidateLength);

    if (options.confirm !== false) {
      const second = await readLineHiddenTty(
        stdin,
        writePrompt,
        "Confirm encryption passphrase: ",
        ttyState,
      );
      if (first !== second) {
        throw new Error("Encryption passphrases did not match.");
      }
    }

    return first;
  }

  const secret = await readLineFromStream(stdin);
  applyPassphraseValidation(secret, shouldValidateLength);
  return secret;
}
