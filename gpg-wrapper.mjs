import { readFile } from "node:fs/promises";
import { spawn } from "node:child_process";

const secrets = JSON.parse(
  await readFile("C:\\Users\\Doc\\_grynibor-secrets\\gmail-coworkers-secrets.json", "utf8")
);
const passphrase = secrets.accounts["gmail-agent-02"].github.gpg_signing_key.passphrase;
if (typeof passphrase !== "string" || passphrase.length === 0) {
  throw new Error("Aris GPG passphrase is missing.");
}

const gpg = "C:\\Program Files\\Git\\usr\\bin\\gpg.exe";
const args = ["--batch", "--pinentry-mode", "loopback", "--passphrase-fd", "0", ...process.argv.slice(2)];
const child = spawn(gpg, args, {
  stdio: ["pipe", "inherit", "inherit"],
  windowsHide: true,
});

child.stdin.end(passphrase + "\n");
child.on("error", (error) => {
  console.error(error.message);
  process.exitCode = 1;
});
child.on("exit", (code, signal) => {
  if (signal) {
    process.exitCode = 1;
  } else {
    process.exitCode = code ?? 1;
  }
});
