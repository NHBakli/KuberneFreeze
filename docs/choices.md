# Choix techniques

Pour chaque besoin : le choix retenu, la raison, et l'alternative écartée.

**Distribution : k3s.** Binaire unique, environ 500 Mo de RAM pour le control plane, configuration déclarative (`/etc/rancher/k3s/config.yaml`). Redémarre seul après l'extinction du soir. *Écarté : kubeadm, plus d'étapes à maintenir et plus de mémoire pour le même résultat sur 3 nœuds.*

**Réseau : Flannel (VXLAN) + contrôleur NetworkPolicy de k3s.** Intégrés à k3s, sans coût mémoire notable, et les NetworkPolicy sont appliquées. *Écarté : Cilium, environ 0,8 Go de plus sur le cluster.*

**Exposition : Traefik avec Ingress, en NodePort 80/443.** ingress-nginx est retiré depuis mars 2026. Le port 80 est requis par le challenge HTTP-01 : on élargit la plage NodePort, et une policy d'admission empêche les abus. Tous les charts savent produire un Ingress. *Écarté : Gateway API, dont le support est encore inégal selon les charts.*

**TLS : cert-manager + Let's Encrypt (HTTP-01).** Imposé. Issuer staging pour itérer, prod pour les services. Les certificats sont sauvegardés pour éviter le quota de 5 certificats identiques par semaine.

**Dashboard : Headlamp.** kubernetes-dashboard est archivé. Headlamp gère OIDC nativement et transmet le token de l'utilisateur à l'API : le RBAC s'applique par personne. Son compte de service n'a aucun droit. *Écarté : kubernetes-dashboard.*

**Monitoring : kube-prometheus-stack.** Standard de fait, CRD ServiceMonitor et PrometheusRule utilisées par tous les charts, Grafana et Alertmanager inclus. *Écarté : VictoriaMetrics, plus léger mais moins répandu. Le gain ne justifie pas l'écart avec les charts.*

**Logs : Loki (monolithique) + Grafana Alloy.** Loki est imposé. Alloy remplace Promtail, arrivé en fin de vie. Alloy lit les logs via l'API Kubernetes, sans montage `hostPath`, ce qui garde le namespace en Pod Security « baseline ». *Écarté : Promtail.*

**GitOps : ArgoCD.** UI qui montre sync et health en direct (utile en démo), OIDC natif, sync waves. *Écarté : FluxCD, sans UI native.*

**Paramètres par cluster : plugin `kustomize-envsubst`.** Les composants restent génériques (`${CLUSTER_DOMAIN}`). Un seul fichier `clusters/<cluster>.yaml` décrit un cluster. La substitution se fait avant le rendu Helm, donc elle atteint aussi les secrets générés par les charts (configuration de dex). *Écarté : un overlay kustomize par cluster et par composant, très répétitif.*

**Secrets : Sealed Secrets, clé fournie par Ansible.** Aucun coffre externe nécessaire. La clé est générée une fois, stockée dans Ansible Vault et restaurée sur chaque nouveau cluster : on peut sceller hors ligne et reconstruire sans perdre les secrets. *Écarté : External Secrets, qui demande AWS Secrets Manager, donc des droits IAM absents du lab de l'école.*

**IdP : Keycloak (Deployment simple + import du realm).** IdP de référence, gestion des groupes, realm versionné dans Git. Déployé sans son opérateur, qui à lui seul réserve 450 Mo. *Écarté : opérateur Keycloak (mémoire) ; LLDAP (plus léger, mais sans interface de login OIDC).*

**Fédération : dex.** Imposé. Instance unique, seul émetteur de tokens. Le dex embarqué d'ArgoCD est désactivé.

**UI sans OIDC : oauth2-proxy + forwardAuth Traefik.** Protège Prometheus et Alertmanager avec le même SSO, réservé au groupe `k8s-admins`.

**Auth de l'API : AuthenticationConfiguration (authn structurée).** Plusieurs audiences (kubectl et Headlamp), préfixes `oidc:`, rechargée sans redémarrage. *Écarté : les flags `--oidc-*`, limités à une seule audience.*

**Stockage : csi-driver-nfs sur l'EFS.** EFS est un serveur NFSv4.1 standard. Le driver crée un sous-dossier par PVC, sans aucun droit IAM. *Écarté : aws-efs-csi-driver, dont le provisionnement dynamique demande des droits IAM sur EFS.*

**Base de Keycloak : CloudNativePG.** Opérateur PostgreSQL maintenu (CNCF), charts officiels. *Écarté : Bitnami, dont les images ne sont plus mises à jour gratuitement depuis 2025.*

**Base de l'application : MySQL Operator (Oracle).** L'app d'origine utilise MySQL. Charts officiels `mysql-operator` (plateforme) et `mysql-innodbcluster` (dépendance du chart de l'app), 1 instance + 1 router, données sur l'EFS. *Écarté : passer l'app en PostgreSQL pour réutiliser CNPG (écart avec l'app fournie) ; Bitnami.*

**Admission : ValidatingAdmissionPolicy.** Imposé. Natif, en CEL, sans webhook à opérer.

**Accès aux VM : SSH tunnelé par SSM.** Aucun port SSH ouvert. *Écarté : le plugin de connexion `aws_ssm` d'Ansible, qui demande un bucket S3.*

**Lab perso : Terraform.** Reproduit le lab de l'école (EIP sur `kube-1`, EFS, SSM, arrêt chaque soir) pour tester sans dépendre de l'école.
