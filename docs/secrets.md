# Secrets

Aucun secret en clair dans Git.

## Où sont les secrets

| Élément | Emplacement | Dans Git |
|---|---|---|
| Mot de passe du vault | `.vault-pass` | **non** : à conserver hors du dépôt |
| Tous les secrets en clair (token k3s, clé Sealed Secrets, mots de passe, webhook Discord) | `ansible/vars/secrets.vault.yml` | oui, chiffré (Ansible Vault, AES-256) |
| Certificat public de scellement | `platform/sealed-secrets/sealing-cert.pem` | oui (public) |
| Secrets Kubernetes | `platform/*/sealedsecret-*.yaml` | oui, chiffrés pour la clé du cluster |
| Secrets de l'application (`APP_KEY`, mots de passe MySQL, pull secret GHCR) | `kube-app/deploy/overlays/prod/sealedsecret-*.yaml` | oui, dans le dépôt `kube-app` |
| Sauvegarde des certificats TLS | `ansible/files/<cluster>-tls-backup.vault.yml` | oui, chiffrée |

## Fonctionnement

```mermaid
flowchart LR
  V[vault Ansible] -->|scripts/seal-secrets.py + kubeseal --cert| S[SealedSecret dans Git]
  S -->|ArgoCD| C[contrôleur Sealed Secrets]
  C -->|clé privée restaurée par Ansible| K[Secret Kubernetes]
```

La clé privée est la même sur tous les clusters, car Ansible la restaure à chaque provisioning. Les SealedSecrets de Git restent donc valides après une reconstruction.

## Opérations courantes

```bash
# Voir ou modifier une valeur
ansible-vault view ansible/vars/secrets.vault.yml
ansible-vault edit ansible/vars/secrets.vault.yml

# Resceller après modification (seulement les secrets concernés)
make seal SECRETS="alertmanager-discord"
git add platform/ && git commit -m "chore(secrets): rotate discord webhook"
```

Secrets de l'application : section `vault_app_secrets` du vault. Le script les écrit dans le dépôt `kube-app`, cloné à côté de celui-ci (sinon `KUBE_APP_DIR=<chemin>`) :

```bash
make seal SECRETS="kube-app-env kube-app-db-root kube-app-db-backup ghcr-pull"
cd ../kube-app && git add deploy/overlays/prod && git commit -m "chore(secrets): reseal app secrets"
```

Le pull secret GHCR demande un token GitHub avec le seul scope `read:packages` (`ghcr_pull_token`). Changer `mysql_root_password` après le premier démarrage ne change pas le mot de passe root dans MySQL : le faire d'abord dans MySQL, puis dans le vault.

Ajouter un secret : ajouter la valeur au vault, puis une entrée dans `definitions()` de `scripts/seal-secrets.py`, puis lancer `make seal SECRETS=<nom>` et référencer le fichier dans le `kustomization.yaml` du composant.

## Mots de passe des utilisateurs de démo

```bash
ansible-vault view ansible/vars/secrets.vault.yml | grep -A3 "users:"
```

Le realm Keycloak n'est importé qu'au premier démarrage. Pour changer un mot de passe ensuite, passer par la console Keycloak (`https://auth.<domaine>/admin`, compte `admin`).
