#!/usr/bin/env python3
"""Generate every platform secret once, encrypted with Ansible Vault.

Creates:
  .vault-pass                              vault password (git-ignored, KEEP IT SAFE)
  ansible/vars/secrets.vault.yml           all secrets, encrypted
  platform/sealed-secrets/sealing-cert.pem public sealing certificate (committed)

Refuses to overwrite an existing vault. Then run scripts/seal-secrets.py.
"""
import base64
import os
import secrets
import subprocess
import sys
import tempfile
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
VAULT_PASS = ROOT / ".vault-pass"
VAULT_FILE = ROOT / "ansible/vars/secrets.vault.yml"
SEALING_CERT = ROOT / "platform/sealed-secrets/sealing-cert.pem"


def password(length: int = 32) -> str:
    return secrets.token_urlsafe(length)


def sealing_key_pair() -> tuple[str, str]:
    with tempfile.TemporaryDirectory() as tmp:
        key, crt = Path(tmp, "tls.key"), Path(tmp, "tls.crt")
        subprocess.run(
            ["openssl", "req", "-x509", "-nodes", "-newkey", "rsa:4096", "-days", "3650",
             "-subj", "/CN=sealed-secret/O=sealed-secret", "-keyout", key, "-out", crt],
            check=True, capture_output=True,
        )
        return crt.read_text(), key.read_text()


def main() -> int:
    if VAULT_FILE.exists():
        print(f"{VAULT_FILE} already exists, nothing done.", file=sys.stderr)
        return 1

    if not VAULT_PASS.exists():
        VAULT_PASS.write_text(password(48) + "\n")
        VAULT_PASS.chmod(0o600)
        print(f"created {VAULT_PASS} -> back it up outside Git")

    crt, key = sealing_key_pair()
    data = {
        "vault_k3s_token": password(48),
        "vault_sealed_secrets_tls_crt": crt,
        "vault_sealed_secrets_tls_key": key,
        "vault_platform_secrets": {
            "keycloak_admin_password": password(),
            "dex_keycloak_client_secret": password(),
            "dex_argocd_client_secret": password(),
            "dex_grafana_client_secret": password(),
            "dex_headlamp_client_secret": password(),
            "dex_oauth2_proxy_client_secret": password(),
            "oauth2_proxy_cookie_secret": secrets.token_hex(16),  # exactly 32 bytes
            "grafana_admin_password": password(),
            "discord_webhook_url": "https://discord.com/api/webhooks/CHANGE_ME",
            "users": {"alice": password(12), "bob": password(12), "carol": password(12)},
        },
        # Application (kube-app repository), sealed into its overlay.
        "vault_app_secrets": {
            "app_key": "base64:" + base64.b64encode(secrets.token_bytes(32)).decode(),
            "mysql_root_password": password(),
            "mysql_app_password": password(),
            "mysql_backup_password": password(),
            "ghcr_username": "CHANGE_ME",
            "ghcr_pull_token": "CHANGE_ME",  # GitHub PAT, scope read:packages only
        },
    }

    VAULT_FILE.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        ["ansible-vault", "encrypt", "--vault-password-file", VAULT_PASS, "--output", VAULT_FILE, "-"],
        input=yaml.safe_dump(data, sort_keys=False), text=True, check=True, capture_output=True,
    )
    os.chmod(VAULT_FILE, 0o600)
    SEALING_CERT.parent.mkdir(parents=True, exist_ok=True)
    SEALING_CERT.write_text(crt)
    print(f"created {VAULT_FILE} and {SEALING_CERT}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
