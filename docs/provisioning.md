# Provisioning

Du compte AWS vide au cluster opérationnel. Toutes les commandes se lancent depuis la racine de `kube-infra`.

## 0. Prérequis (poste local)

| Outil | Usage |
|---|---|
| `terraform` ≥ 1.9 | lab perso uniquement |
| `ansible` (core ≥ 2.17) | provisioning |
| `aws` CLI v2 + `session-manager-plugin` | accès SSM aux nœuds |
| `kubectl`, `kubectl oidc-login` (kubelogin) | accès au cluster |
| `helm` 3, `kustomize` 5 | rendu des composants |
| `kubeseal` | chiffrement des secrets |

Il faut aussi des identifiants AWS actifs (`aws configure` ou `aws sso login`) et une clé SSH `~/.ssh/id_ed25519.pub`.

## 1. Secrets (une seule fois par projet)

```bash
make secrets   # crée .vault-pass, ansible/vars/secrets.vault.yml, platform/sealed-secrets/sealing-cert.pem
make seal      # génère les platform/*/sealedsecret-*.yaml
```

> **`.vault-pass` n'est pas dans Git.** Garde-le en lieu sûr : sans lui, tous les secrets sont perdus. Voir [secrets.md](secrets.md).

Webhook Discord : `ansible-vault edit ansible/vars/secrets.vault.yml` (clé `discord_webhook_url`), puis `make seal SECRETS=alertmanager-discord`.

## 2. Machines

### Lab perso (Terraform)

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars   # email ACME, URL des deux dépôts
make infra-plan    # relire le plan
make infra-apply   # environ 3 x t3.medium, EIP, EFS
```

Terraform génère deux fichiers :

- `ansible/inventories/aws-perso/hosts.yml` : IDs d'instance et IP ;
- `clusters/aws-perso.yaml` : domaine sslip.io, DNS de l'EFS, dépôt Git.

Un arrêt automatique éteint les instances à 20 h (Europe/Paris), comme sur le lab de l'école. Pour les rallumer : `aws ec2 start-instances --instance-ids ...`.

### Lab de l'école

Écrire ces deux fichiers à la main, sur le modèle de `terraform/templates/` :

```bash
mkdir -p ansible/inventories/epitech/group_vars
cp -r ansible/inventories/aws-perso/group_vars/all ansible/inventories/epitech/group_vars/
# éditer ansible/inventories/epitech/hosts.yml   (IDs d'instance, IP privées, IP publique de kube-1)
# éditer clusters/epitech.yaml                   (CLUSTER_DOMAIN, EFS_SERVER, REPO_URL...)
```

Vérifier que le Security Group de `kube-1` ouvre bien 80 et 443.

## 3. Dépôt Git

ArgoCD lit `REPO_URL` et `APP_REPO_URL` (dans `clusters/<cluster>.yaml`). Pousser les deux dépôts avant le provisioning. Pour un dépôt privé, ajouter dans le vault :

```yaml
vault_gitops_repo_credentials:
  url: https://github.com/<owner>     # préfixe : couvre kube-infra et kube-app
  username: <user>
  password: <token lecture seule>
```

## 4. Cluster

```bash
make provision                  # CLUSTER=aws-perso par défaut
make provision CLUSTER=epitech  # lab de l'école
```

Ce que fait `site.yml` :

| Étape | Rôle | Résultat |
|---|---|---|
| 1 | `common` | hostname, paquets (dont `nfs-common`), modules noyau, sysctl, pas de swap |
| 2 | `efs_mount` | EFS monté sur `kube-1`, dossier `/k8s` créé (racine des volumes) |
| 3 | `k3s_server` | k3s épinglé, config (OIDC, NodePort 80+, chiffrement des secrets), kubeconfig admin récupéré dans `.kube/` |
| 4 | `k3s_agent` | `kube-2` et `kube-3` rejoignent le cluster par l'IP privée de `kube-1` |
| 5 | `gitops_bootstrap` | clé Sealed Secrets restaurée, certificats restaurés si une sauvegarde existe, ArgoCD installé, Application `root` créée |

Le playbook est idempotent : un second passage affiche `changed=0`.

## 5. Vérifier

```bash
make tunnel                                       # terminal 1, reste ouvert
export KUBECONFIG=$PWD/.kube/aws-perso-admin.yaml # terminal 2 (accès d'urgence)
kubectl get nodes -o wide                         # 3 nœuds Ready
kubectl -n argocd get applications                # toutes Synced / Healthy (5 à 10 min)
kubectl get certificates -A                       # toutes READY=True
```

Puis, avec l'accès OIDC :

```bash
make kubeconfig
export KUBECONFIG=$PWD/.kube/aws-perso-oidc.yaml
kubectl get pods -A          # ouvre le navigateur : login Keycloak (alice)
kubectl auth whoami          # oidc:alice@kubefreeze.local, groupes oidc:k8s-admins
```

Les UI sont listées dans [architecture.md](architecture.md#exposition).

## 6. Sauvegarder les certificats

Une fois les certificats `READY`, lancer :

```bash
make backup-tls   # ansible/files/<cluster>-tls-backup.vault.yml (chiffré)
```

Un cluster reconstruit les réutilise au lieu d'en redemander à Let's Encrypt, qui limite à 5 certificats identiques par semaine.

## Repartir de zéro

```bash
make reset        # désinstalle k3s (demande confirmation). Les données EFS restent.
make provision
```

Pour supprimer aussi les machines : `make infra-destroy`.
