# sealed-secrets

Controlador de **Sealed Secrets** v0.41.2 (chart 2.22.0), instalado por la
Application [`sealed-secrets`](../../apps/sealed-secrets.yaml) en `kube-system`.

Los Secrets del proyecto se guardan en Git **cifrados** (`*-sealedsecret.yaml`).
Solo este controlador tiene la llave para descifrarlos y crear los Secrets
reales, que existen únicamente en el clúster.

| Archivo | Qué hace |
|---|---|
| [`values.yaml`](values.yaml) | Nombre que `kubeseal` busca por defecto, nodo de métricas, recursos y sin proxy abierto a todos los usuarios |
| [`sellar.sh`](sellar.sh) | Cifra un Secret que ya existe en el clúster sin mostrar su valor |

## Los 7 SealedSecrets

| Namespace | Secret | Archivo |
|---|---|---|
| `tienda` | `postgres-admin`, `postgres-app` | [`tienda/postgres/`](../../tienda/postgres/) |
| `monitoring` | `grafana-admin`, `telegram-bot` | [`monitoring/secretos/`](../../monitoring/secretos/) |
| `ci` | `dockerhub`, `github-gitops`, `github-webhook` | [`equipoEmpiroso-app/tekton/`](https://github.com/obeedt/equipoEmpiroso-app/tree/main/tekton) |

## Uso (en k8s-cp, con `kubeseal` 0.41.2)

```bash
# Cifrar un Secret que ya existe
bash plataforma/sealed-secrets/sellar.sh monitoring telegram-bot monitoring/secretos

# Cambiar un valor: se arma el Secret en local y se cifra
read -rsp "Token nuevo: " T; echo
kubectl -n monitoring create secret generic telegram-bot --from-literal=token="$T" \
  --dry-run=client -o json | kubeseal --format yaml > monitoring/secretos/telegram-bot-sealedsecret.yaml
unset T
```

Luego `git push`: Argo CD aplica el SealedSecret y el controlador actualiza el Secret.

## La llave privada

Vive en `kube-system` (Secret `sealed-secrets-key…`) y tiene un respaldo
**fuera de Git**. Para restaurarla en un clúster nuevo:

```bash
kubectl apply -f llave-sealed-secrets.yaml
kubectl -n kube-system delete pod -l app.kubernetes.io/name=sealed-secrets
```

Documentación completa: [`docs/09-sealed-secrets.md`](../../docs/09-sealed-secrets.md).
