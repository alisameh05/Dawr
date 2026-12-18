#!/usr/bin/env node

import { runCliAsync } from "./parser";

void runCliAsync(process.argv.slice(2), {
  writeOut: (text) => process.stdout.write(text),
  writeErr: (text) => process.stderr.write(text),
})
  .then((exitCode) => {
    process.exitCode = exitCode;
  })
  .catch((err) => {
    const message = err instanceof Error ? err.message : String(err);
    process.stderr.write(`Error: ${message}\n`);
    process.exitCode = 1;
  });
