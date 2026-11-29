# Architecture

## Vue d'ensemble

```mermaid
flowchart LR
  user((Utilisateur)) -->|"HTTPS *.IP.sslip.io"| T["Traefik<br/>NodePort 80/443"]
  subgraph cluster [Cluster k3s]
    T --> KC[Keycloak] & DEX[dex] & ARGO[ArgoCD] & HL[Headlamp] & GF[Grafana]
    T -->|forwardAuth| O2P[oauth2-proxy] --> PROM[Prometheus] & AM[Alertmanager]
    DEX -->|connecteur OIDC| KC
    ARGO & HL & GF & O2P -.OIDC.-> DEX
    API[kube-apiserver] -.valide les JWT.-> DEX
    KC --> KCDB[(PostgreSQL CNPG)]
    ALLOY[Alloy] --> LOKI[Loki]
    GF --> LOKI & PROM
    AM -->|webhook| DISCORD((Discord))
  end
  kubectl -->|tunnel SSM + kubelogin| API
  ARGO -->|pull| GIT[(Git : kube-infra / kube-app)]
  KCDB --> EFS[(EFS)]
```

## Nœuds

| Nœud | Rôle | Réseau |
|---|---|---|
| `kube-1` | serveur k3s (control plane + worker) | IP publique fixe (EIP) : seul point d'entrée |
| `kube-2`, `kube-3` | agents k3s (workers) | IP publique changeante, jamais utilisée |

Les nœuds communiquent par leurs IP privées (stables). Flannel (VXLAN) relie les pods, et le contrôleur NetworkPolicy de k3s applique les règles réseau.

## Exposition

- Traefik est un Service `NodePort` sur les ports **80 et 443** (plage NodePort élargie à `80-32767`). Seul `kube-1` accepte ces ports dans le Security Group.
- Noms : `<service>.<ip-avec-tirets>.sslip.io`, par exemple `grafana.15-236-10-20.sslip.io`.
- Le port 80 redirige vers 443, sauf pour les challenges HTTP-01 de Let's Encrypt, que Let's Encrypt suit à travers la redirection.
- La policy `restrict-nodeport` interdit tout autre Service NodePort ou LoadBalancer : la plage commençant à 80, un NodePort aléatoire pourrait masquer un port système.
- L'API Kubernetes n'est pas exposée sur Internet. On y accède par un tunnel SSM (`make tunnel`).

| URL | Service | Authentification |
|---|---|---|
| `auth.<domaine>` | Keycloak (IdP) | comptes Keycloak |
| `dex.<domaine>` | dex (émetteur OIDC) | redirige vers Keycloak |
| `argocd.<domaine>` | ArgoCD | OIDC natif |
| `grafana.<domaine>` | Grafana | OIDC natif |
| `headlamp.<domaine>` | Headlamp | OIDC natif, token transmis à l'API |
| `prometheus.<domaine>` | Prometheus | oauth2-proxy (groupe `k8s-admins`) |
| `alertmanager.<domaine>` | Alertmanager | oauth2-proxy (groupe `k8s-admins`) |
| `oauth.<domaine>` | oauth2-proxy (callback) | — |

## Authentification

```mermaid
sequenceDiagram
  participant U as Utilisateur
  participant G as Grafana / ArgoCD / Headlamp / kubectl
  participant D as dex
  participant K as Keycloak
  U->>G: accès
  G->>D: redirection OIDC (client_id de l'outil)
  D->>K: redirection (connecteur OIDC, client "dex")
  U->>K: login + mot de passe
  K-->>D: ID token (email, groups)
  D-->>G: ID token signé par dex (email, groups)
  G->>G: rôle selon le groupe
```

- **Keycloak** stocke les utilisateurs et les groupes (realm `kube`).
- **dex** est le seul émetteur de tokens : tous les outils et l'API Kubernetes ne font confiance qu'à lui.
- L'**API server** valide les tokens dex grâce à `AuthenticationConfiguration` (audiences `kubernetes` et `headlamp`). Utilisateur : `oidc:<email>`, groupes : `oidc:<groupe>`.

| Groupe Keycloak | Kubernetes | ArgoCD | Grafana | Prometheus / Alertmanager |
|---|---|---|---|---|
| `k8s-admins` | `cluster-admin` | admin | Admin | accès |
| `k8s-viewers` | `view` | lecture | Viewer | refusé |
| `app-devs` | `edit` sur le namespace `app` | sync de l'Application `kube-app` | Editor | refusé |

Utilisateurs de démo : `alice` (admins), `bob` (viewers), `carol` (app-devs). Les mots de passe sont dans le vault.

## GitOps

```mermaid
flowchart LR
  A[Ansible] -->|1. installe| ARGO[ArgoCD]
  A -->|2. crée| ROOT[Application root]
  ROOT -->|rend platform/apps| APPS[18 Applications]
  APPS -->|plugin kustomize-envsubst| C[platform/&lt;composant&gt;]
  APPS -->|app-onboarding| APP[Application kube-app]
  APP -->|deploy/overlays/prod| KA[(dépôt kube-app)]
```

- **Ansible** installe k3s, restaure la clé Sealed Secrets, applique `namespaces`, `sealed-secrets`, `prometheus-operator-crds` et `argocd`, puis crée l'Application `root`. Ensuite, Ansible ne touche plus au cluster.
- **ArgoCD** déploie et réconcilie tout le reste, y compris lui-même.
- **Plugin `kustomize-envsubst`** : remplace les `${CLUSTER_DOMAIN}`, `${EFS_SERVER}`... des sources par les valeurs de `clusters/<cluster>.yaml`, puis exécute `kustomize build --enable-helm`. Le même script sert en local (`scripts/render.sh`) : ce qui est validé est exactement ce qu'ArgoCD déploie.

Ordre de déploiement (sync waves) :

| Wave | Composants | Pourquoi |
|---|---|---|
| -10 | namespaces | tout le reste s'y installe |
| -9 | sealed-secrets, prometheus-operator-crds | déchiffrer les secrets, CRD ServiceMonitor |
| -8 | cert-manager, cnpg-operator, mysql-operator, storage | CRD et opérateurs |
| -7 | traefik, policies, rbac | entrée HTTP, contrôle d'admission, droits |
| -6 | keycloak | IdP |
| -5 | dex | dépend de Keycloak |
| -4 | oauth2-proxy | dépend de dex |
| -3 | argocd, headlamp, monitoring, logging | outils, en OIDC |
| 0 | app-onboarding | AppProject `app`, Application `kube-app`, quota et limites du namespace `app` |

## Application

`platform/app-onboarding` enregistre l'application. Tout le reste vit dans le dépôt `kube-app` (chart, overlay, CI).

| Élément | Où | Rôle |
|---|---|---|
| Namespace `app` | `platform/namespaces` | Pod Security `baseline` (init containers de l'opérateur MySQL), VAP actives (`kubefreeze.io/policy-enforce`) |
| AppProject `app` | `platform/app-onboarding` | seul le dépôt `kube-app`, seul le namespace `app`, aucune ressource de niveau cluster, ni ResourceQuota ni LimitRange |
| ResourceQuota, LimitRange | `platform/app-onboarding` | plafond du namespace et valeurs par défaut |
| MySQL Operator | `platform/mysql-operator` | gère l'InnoDBCluster déclaré par le chart de l'app |
| Santé InnoDBCluster | `platform/argocd/values.yaml` | `Healthy` une fois `ONLINE`, pour que les migrations attendent la base |
| Secrets de l'app | vault, puis `scripts/seal-secrets.py` | scellés directement dans `kube-app/deploy/overlays/prod/` |

## Stockage

| Classe | Support | Usage |
|---|---|---|
| `efs-nfs` | EFS du groupe (csi-driver-nfs), un sous-dossier par PVC | bases de données (Keycloak, app), sauvegardes |
| `local-path` (défaut k3s) | disque du nœud | Prometheus et Loki : leurs index ne supportent pas NFS |

## Observabilité

- **Métriques** : kube-prometheus-stack (Prometheus, Alertmanager, Grafana, node-exporter, kube-state-metrics). Rétention de 3 jours.
- **Logs** : Alloy lit les logs des pods et les événements Kubernetes via l'API, puis les envoie à Loki (rétention 72 h). On les consulte dans Grafana (Explore, source Loki).
- **Alertes** : règles par défaut, plus `platform` (certificats, ArgoCD Degraded/OutOfSync, CronJob en échec). Notifications envoyées sur Discord.
