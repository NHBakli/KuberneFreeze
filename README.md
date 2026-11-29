# kube-infra

Infrastructure du projet Kube : un cluster k3s de 3 nœuds sur AWS, provisionné par Ansible, dont toute la plateforme est déployée par ArgoCD depuis ce dépôt.

L'application vit dans un dépôt séparé : `kube-app`.

## Contenu

| Dossier | Rôle |
|---|---|
| `terraform/` | Réplique du lab de l'école sur un compte AWS personnel (VPC, 3 EC2, EIP, EFS, SSM). Optionnel. |
| `ansible/` | Provisioning du cluster : OS, EFS, k3s, puis bootstrap d'ArgoCD. |
| `clusters/` | Paramètres de chaque cluster (domaine, EFS, dépôt Git). Source unique pour Ansible et ArgoCD. |
| `platform/` | Un dossier kustomize par composant. ArgoCD les déploie via l'app-of-apps `platform/apps`. |
| `scripts/` | Rendu, validation, secrets, tunnel, kubeconfig OIDC. |
| `docs/` | Documentation. |

## Démarrage rapide

```bash
make secrets          # une seule fois : vault Ansible + clé Sealed Secrets
make seal             # génère les SealedSecrets depuis le vault
make validate         # rend et valide tous les composants
make infra-plan       # (lab perso) relire le plan Terraform
make infra-apply
make provision        # cluster complet : nœuds -> k3s -> ArgoCD -> plateforme
```

Détail pas à pas : [docs/provisioning.md](docs/provisioning.md).

## Documentation

- [Architecture](docs/architecture.md) : composants, flux réseau, authentification, ordre de déploiement.
- [Provisioning](docs/provisioning.md) : du compte AWS vide au cluster opérationnel.
- [Choix techniques](docs/choices.md) : chaque outil, et pourquoi.
- [Secrets](docs/secrets.md) : vault, Sealed Secrets, rotation.
- [Exploitation](docs/runbook.md) : démarrage quotidien, accès, dépannage.
- [Mise à jour du cluster](docs/upgrade.md) : k3s, composants, drain des nœuds.
