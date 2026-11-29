# Exploitation

## Démarrage quotidien

Les VM s'éteignent chaque soir. Au rallumage, k3s, puis tous les pods, redémarrent seuls. L'IP publique de `kube-1` ne change pas, donc les noms et les certificats restent valides.

```bash
make tunnel                                    # terminal dédié
export KUBECONFIG=$PWD/.kube/aws-perso-oidc.yaml
kubectl get nodes                              # 3 Ready après 2 à 3 minutes
kubectl -n argocd get applications             # Synced / Healthy
```

## Accès

| Besoin | Comment |
|---|---|
| UI (ArgoCD, Grafana, Headlamp...) | navigateur, login Keycloak |
| kubectl nominatif | `make tunnel` + `make kubeconfig` |
| kubectl d'urgence (cluster-admin, sans OIDC) | `make tunnel` + `.kube/<cluster>-admin.yaml` |
| Shell sur un nœud | `aws ssm start-session --target <instance-id>` |

## Dépannage

| Symptôme | Vérification | Cause fréquente |
|---|---|---|
| Une Application reste `OutOfSync` ou `Degraded` | UI ArgoCD, ou `kubectl -n argocd get app <nom> -o yaml` (section `status.conditions`) | erreur de rendu : lancer `scripts/render.sh <cluster> platform/<nom>` en local |
| Certificat non émis | `kubectl get certificate,challenge -A`, puis `kubectl describe challenge -n <ns>` | port 80 fermé, nom sslip.io erroné, quota Let's Encrypt |
| Login OIDC en erreur | `kubectl -n auth logs deploy/dex` | Keycloak pas encore prêt, secret client différent entre dex et l'outil |
| `kubectl` répond `Unauthorized` en OIDC | `kubectl oidc-login get-token ...` (voir le kubeconfig), puis `sudo journalctl -u k3s` sur `kube-1` | dex injoignable depuis `kube-1`, certificat dex non valide |
| Pod `Pending` | `kubectl describe pod` | requests trop élevées, PVC non lié (EFS injoignable) |
| Requête refusée par l'admission | message du refus | policy `kubefreeze.io/...` : corriger le manifest (ressources, labels, registre, tag) |
| SealedSecret non déchiffré | `kubectl -n sealed-secrets logs deploy/sealed-secrets-controller` | clé non restaurée : relancer `make provision` |

## Rendu local d'un composant

```bash
scripts/render.sh aws-perso platform/monitoring | less   # exactement ce qu'ArgoCD applique
make validate                                            # tous les composants + schémas
```

## Ajouter un composant de plateforme

1. Créer `platform/<nom>/kustomization.yaml` (chart épinglé, `valuesFile`, labels).
2. Ajouter `platform/apps/application-<nom>.yaml` avec la bonne sync wave, puis le référencer dans `platform/apps/kustomization.yaml`.
3. Si le composant a besoin d'un namespace, l'ajouter dans `platform/namespaces/`.
4. Lancer `make validate` et `make lint`, puis commit et push. ArgoCD fait le reste.
