# Aris Dalen

**Role:** Theoretical Physics & Simulation Lead

This private repository is the workspace for Aris Dalen's work. Keep credentials, private keys, and recovery data out of the repository.

GitHub authentication and commit signing are configured separately from Nella Vey. The local setup script restores the SSH host alias, Windows SSH agent key, Git identity, GPG signing key, and pre-commit hook.

## GitHub setup

- Private repository: [`aris-dalen/aris-dalen`](https://github.com/aris-dalen/aris-dalen)
- SSH alias: `github-aris`
- GPG signing identity: `371927293+aris-dalen@users.noreply.github.com`
- SSH and GPG public keys are registered on the `aris-dalen` account.
- SSH and GPG private keys are passphrase-protected. Passphrases are stored only in the restricted local secrets JSON and preloaded at commit/sign-in time.
- Git author and committer attribution use the bare no-reply email; the GPG UID remains `Aris Dalen <371927293+aris-dalen@users.noreply.github.com>`.
- Both private key files are passphrase-protected. The SSH key and GPG key are preloaded from the restricted local secrets JSON by the recovery script and Node GPG wrapper.
- Final protected GPG key: `EDBBF58EF730197E983E1DE0AB02A9D66EECE887`.
