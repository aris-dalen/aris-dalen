# Aris Dalen

**Role:** Theoretical Physics & Simulation Lead

This private repository is the workspace for Aris Dalen's work. Keep credentials, private keys, and recovery data out of the repository.

GitHub authentication and commit signing are configured separately from Nella Vey. The local setup script restores the SSH host alias, Windows SSH agent key, Git identity, GPG signing key, and pre-commit hook.

## Local setup

- SSH and GPG private keys are passphrase-protected.
- Passphrases are stored only in the restricted local secrets JSON.
- Run `setup-aris-auth.ps1` to restore the local SSH and GPG configuration and verify the keys.
