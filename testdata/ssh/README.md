# SSH test vectors

Key files, fingerprints and certificates were produced by `ssh-keygen` of OpenSSH 10.6p1 (`OPENSSH_VERSION`). The private keys are test keys with no other use; `ed25519_encrypted` and `rsa_encrypted` use the passphrase `correct horse`. The `.fingerprint` files hold the output of `ssh-keygen -l`. The `*-cert.pub` files are certificates signed by `ca` with `ssh-keygen -s`; `ecdsa256_expired-cert.pub` is valid only from 2020-01-01 to 2021-01-01, and the others from 2026-01-01 to 2036-12-31.

The expected values of `testdata/run/std_bcrypt_pbkdf.low` come from python `bcrypt` 5.0.0 (`kdf`), and those of `testdata/run/std_rsa_mod_pow.low` from python's `pow`.
