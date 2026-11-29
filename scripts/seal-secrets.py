#!/usr/bin/env python3
"""Generate the SealedSecrets of the platform from the Ansible Vault.

Usage: scripts/seal-secrets.py [secret-name ...]
  Without arguments, every secret is (re)sealed. Sealing is not deterministic:
  only reseal what changed, e.g. `scripts/seal-secrets.py alertmanager-discord`.

Platform secrets are written under platform/<component>/. Application secrets
(namespace "app") are written into the kube-app repository, cloned next to this
one by default (override with KUBE_APP_DIR), under deploy/overlays/prod/.

To change a value: `ansible-vault edit ansible/vars/secrets.vault.yml`, then reseal.
No cluster is needed: sealing uses the public certificate only.
"""
import json
import os
import subprocess
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
VAULT_PASS = ROOT / ".vault-pass"
VAULT_FILE = ROOT / "ansible/vars/secrets.vault.yml"
SEALING_CERT = ROOT / "platform/sealed-secrets/sealing-cert.pem"
KUBE_APP_DIR = Path(os.environ.get("KUBE_APP_DIR", ROOT.parent / "kube-app")).resolve()
APP_OVERLAY = KUBE_APP_DIR / "deploy/overlays/prod"


def load_vault() -> dict:
    out = subprocess.run(
        ["ansible-vault", "view", "--vault-password-file", VAULT_PASS, VAULT_FILE],
        check=True, capture_output=True, text=True,
    ).stdout
    return yaml.safe_load(out)


def dockerconfigjson(registry: str, username: str, token: str) -> str:
    return json.dumps({"auths": {registry: {"username": username, "password": token}}})


def app_definitions(a: dict) -> list[dict]:
    """Secrets of the application namespace, sealed into the kube-app repository."""
    common = dict(namespace="app", repo="app", labels={"app.kubernetes.io/part-of": "kube-app"})
    return [
        dict(common, name="kube-app-env",
             data={"APP_KEY": a["app_key"], "DB_PASSWORD": a["mysql_app_password"]}),
        # Keys expected by the MySQL Operator (credentials.root.secretName).
        dict(common, name="kube-app-db-root",
             data={"rootUser": "root", "rootHost": "%", "rootPassword": a["mysql_root_password"]}),
        dict(common, name="kube-app-db-backup",
             data={"password": a["mysql_backup_password"]}),
        dict(common, name="ghcr-pull", type="kubernetes.io/dockerconfigjson",
             data={".dockerconfigjson": dockerconfigjson("ghcr.io", a["ghcr_username"], a["ghcr_pull_token"])}),
    ]


def definitions(s: dict) -> list[dict]:
    """(namespace, name, component dir, extra labels, data) of every platform secret."""
    users = s["users"]
    return [
        dict(namespace="argocd", name="argocd-oidc", component="argocd",
             labels={"app.kubernetes.io/part-of": "argocd"},  # required by ArgoCD for $secret:key
             data={"clientSecret": s["dex_argocd_client_secret"]}),
        dict(namespace="auth", name="keycloak-admin", component="keycloak",
             data={"username": "admin", "password": s["keycloak_admin_password"]}),
        dict(namespace="auth", name="keycloak-realm-secrets", component="keycloak",
             data={"dex-client-secret": s["dex_keycloak_client_secret"],
                   "alice-password": users["alice"],
                   "bob-password": users["bob"],
                   "carol-password": users["carol"]}),
        dict(namespace="auth", name="dex-secrets", component="dex",
             data={"KEYCLOAK_CLIENT_SECRET": s["dex_keycloak_client_secret"],
                   "ARGOCD_CLIENT_SECRET": s["dex_argocd_client_secret"],
                   "GRAFANA_CLIENT_SECRET": s["dex_grafana_client_secret"],
                   "HEADLAMP_CLIENT_SECRET": s["dex_headlamp_client_secret"],
                   "OAUTH2_PROXY_CLIENT_SECRET": s["dex_oauth2_proxy_client_secret"]}),
        dict(namespace="auth", name="oauth2-proxy-secrets", component="oauth2-proxy",
             data={"client-id": "oauth2-proxy",
                   "client-secret": s["dex_oauth2_proxy_client_secret"],
                   "cookie-secret": s["oauth2_proxy_cookie_secret"]}),
        dict(namespace="headlamp", name="headlamp-oidc", component="headlamp",
             data={"OIDC_CLIENT_SECRET": s["dex_headlamp_client_secret"]}),
        dict(namespace="monitoring", name="grafana-oidc", component="monitoring",
             data={"GF_AUTH_GENERIC_OAUTH_CLIENT_SECRET": s["dex_grafana_client_secret"]}),
        dict(namespace="monitoring", name="grafana-admin", component="monitoring",
             data={"admin-user": "admin", "admin-password": s["grafana_admin_password"]}),
        dict(namespace="monitoring", name="alertmanager-discord", component="monitoring",
             data={"webhook-url": s["discord_webhook_url"]}),
    ]


def seal(d: dict) -> str:
    secret = {
        "apiVersion": "v1",
        "kind": "Secret",
        "metadata": {
            "name": d["name"],
            "namespace": d["namespace"],
            "labels": {
                "app.kubernetes.io/name": d["name"],
                "app.kubernetes.io/part-of": "kube-platform",
                "app.kubernetes.io/managed-by": "sealed-secrets",
                **d.get("labels", {}),
            },
        },
        "type": d.get("type", "Opaque"),
        "stringData": d["data"],
    }
    return subprocess.run(
        ["kubeseal", "--cert", SEALING_CERT, "--format", "yaml"],
        input=yaml.safe_dump(secret), check=True, capture_output=True, text=True,
    ).stdout


def target_of(d: dict) -> Path:
    name = f"sealedsecret-{d['name']}.yaml"
    if d.get("repo") == "app":
        return APP_OVERLAY / name
    return ROOT / "platform" / d["component"] / name


def main(selected: list[str]) -> int:
    vault = load_vault()
    defs = definitions(vault["vault_platform_secrets"])
    if "vault_app_secrets" in vault:
        defs += app_definitions(vault["vault_app_secrets"])
    for d in defs:
        if selected and d["name"] not in selected:
            continue
        target = target_of(d)
        if not target.parent.is_dir():
            print(f"skipped {d['namespace']}/{d['name']}: {target.parent} not found", file=sys.stderr)
            continue
        header = "# Generated by kube-infra scripts/seal-secrets.py from the Ansible Vault. Do not edit.\n"
        target.write_text(header + seal(d))
        print(f"sealed {d['namespace']}/{d['name']} -> {target}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
