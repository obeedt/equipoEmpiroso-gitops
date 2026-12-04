# equipoEmpiroso-gitops

Repositorio GitOps del **Proyecto 3 · Boletera de conciertos** (TicketMK).

Aquí viven los manifiestos de Kubernetes de toda la plataforma. **Argo CD lee
este repositorio y lo aplica al clúster**: ningún cambio se hace con
`kubectl apply`, todo entra por Git.

El código de los microservicios y el pipeline de Tekton están en
[equipoEmpiroso-app](https://github.com/obeedt/equipoEmpiroso-app).

- **Presentación** (PDF): [docs/TicketMK-presentacion.pdf](docs/TicketMK-presentacion.pdf)
- **Video de respaldo** de la demo (máx. 5 min): https://youtu.be/t2e1Gv1_G2w

## Arquitectura

```mermaid
flowchart TB
    dev(["Desarrollador"]) -- "git push" --> app["GitHub · equipoEmpiroso-app"]
    app -- "webhook HTTPS firmado" --> funnel["Tailscale Funnel en k8s-w3"]
    user(["Usuario en la tailnet"]) -- "http://*.nip.io" --> traefik

    subgraph cluster["Clúster kubeadm 1.37 · 4 nodos unidos por Tailscale · Flannel VXLAN"]
        direction TB
        subgraph w3["k8s-w3 · rol metricas"]
            tekton["Tekton<br/>clonar · pruebas · Buildah · actualizar GitOps"]
            prom["Prometheus"]
            am["Alertmanager"]
            graf["Grafana"]
        end
        subgraph w1["k8s-w1 · rol app"]
            traefik["Traefik · Ingress"]
            argocd["Argo CD<br/>24 Applications"]
            tienda["Tienda<br/>frontend ×2 · svc-eventos ×2<br/>svc-reservaciones · svc-ordenes"]
            pg[("PostgreSQL<br/>StatefulSet")]
        end
        subgraph cp["k8s-cp · control plane"]
            nfs[("NFS /srv/nfs")]
        end
        subgraph w2["k8s-w2 · rol logs"]
            fb["Fluent Bit<br/>DaemonSet en los 4 nodos"]
            jaeger["Jaeger"]
            os[("OpenSearch")]
            osd["OpenSearch Dashboards"]
        end
    end

    funnel --> tekton
    tekton -- "imagen :SHA" --> hub[("Docker Hub")]
    tekton -- "commit con la etiqueta" --> gitops["GitHub · equipoEmpiroso-gitops"]
    gitops -- "revisa cada ~3 min" --> argocd
    argocd -- "sync: prune + selfHeal" --> tienda
    hub -. "pull" .-> tienda
    traefik --> tienda
    tienda --> pg
    pg -- "PVC" --- nfs
    prom -- "/metrics" --> tienda
    prom --> am -- "alertas y resueltos" --> tg(["Telegram"])
    graf --> prom
    tienda -- "logs JSON" --> fb --> os
    tienda -- "trazas OTLP" --> jaeger --> os
    osd --> os
```

**Cómo fluye un cambio:** un `git push` al repo app llega por webhook a Tekton,
que corre las pruebas, construye la imagen con Buildah, la publica en Docker
Hub con el SHA corto del commit como etiqueta y escribe esa etiqueta en este
repositorio. Argo CD ve el commit y despliega la imagen nueva. Prometheus mide
cada servicio, Alertmanager avisa por Telegram, Fluent Bit lleva los logs a
OpenSearch y Jaeger guarda las trazas, también en OpenSearch.

**Por qué cada carga en su nodo:** la tienda y lo que la expone (Traefik,
Argo CD) en k8s-w1; OpenSearch y Prometheus, que son los que más memoria usan,
cada uno en su propio worker, para que si uno se queda sin memoria no tumbe al
otro ni a la tienda. Los datos de PostgreSQL van en NFS; los de Prometheus,
Grafana y OpenSearch en `local-path`, en el disco de su worker. El detalle está
en [`cluster/README.md`](cluster/README.md) y en
[`docs/03-ingress-y-almacenamiento.md`](docs/03-ingress-y-almacenamiento.md).

## Estructura

| Carpeta | Qué va ahí |
|---|---|
| [`cluster/`](cluster/) | Instalación del clúster con Ansible (4 nodos, kubeadm, Flannel sobre Tailscale) y su documentación |
| [`apps/`](apps/) | Applications de Argo CD (patrón app-of-apps) |
| [`plataforma/`](plataforma/) | Argo CD, Ingress controller, StorageClasses, namespaces, Tekton y Sealed Secrets |
| [`tienda/`](tienda/) | Microservicios de la boletera, la base de datos PostgreSQL y el generador de tráfico |
| [`monitoring/`](monitoring/) | Prometheus, Grafana, dashboards, alertas y Telegram |
| [`logging/`](logging/) | Logs centralizados y trazas (OpenSearch, Fluent Bit, Jaeger) |
| [`docs/`](docs/) | Documentación de cada etapa, mejoras siguientes y evidencias |

## Versiones

Todas fijas: ninguna imagen ni chart usa `latest` ni rangos. Cada una se revisó
contra Kubernetes 1.37; las fuentes y el porqué de cada versión están en el
documento de su etapa.

| Capa | Componente | Versión | Dónde se fija |
|---|---|---|---|
| **Clúster** | Rocky Linux | 10.2 | VMs |
| | Kubernetes (kubeadm, kubelet, kubectl) | **1.37.2** | [`cluster/group_vars/all.yml`](cluster/group_vars/all.yml) |
| | containerd | 2.4.2 | ídem |
| | Flannel | v0.28.10 | ídem |
| | Helm (solo para instalar Argo CD) | v4.3.1 | ídem |
| **Plataforma** | Argo CD | v3.6.1 (chart `argo-cd` 10.18.0) | [`plataforma/argocd/`](plataforma/argocd/) |
| | Traefik | v3.7.17 (chart 42.2.0) | [`apps/traefik.yaml`](apps/traefik.yaml) |
| | csi-driver-nfs | chart 4.13.6 | [`apps/nfs-csi.yaml`](apps/nfs-csi.yaml) |
| | local-path-provisioner | v0.0.37 | [`plataforma/local-path/`](plataforma/local-path/) |
| | Sealed Secrets (controlador y `kubeseal`) | v0.41.2 (chart 2.22.0) | [`apps/sealed-secrets.yaml`](apps/sealed-secrets.yaml) |
| **CI** | Tekton Pipelines | v1.18.0 (LTS) | [`plataforma/tekton/`](plataforma/tekton/) |
| | Tekton Triggers | v0.37.2 (LTS) | ídem |
| | Tekton Dashboard | v0.74.0 (LTS) | ídem |
| | Buildah | v1.45.1 | [`equipoEmpiroso-app/tekton`](https://github.com/obeedt/equipoEmpiroso-app/tree/main/tekton) |
| | alpine/git | v2.54.0 | ídem |
| **Tienda** | Python (imagen base) | 3.14.10-slim-trixie | `Containerfile` de cada servicio |
| | FastAPI | 0.162.0 | `requirements.txt` de cada servicio |
| | OpenTelemetry SDK / instrumentaciones | 1.45.2 / 0.66b2 | ídem |
| | PostgreSQL | 18.7 | [`tienda/postgres/`](tienda/postgres/) |
| **Monitoreo** | kube-prometheus-stack | chart 92.18.0 | [`apps/kube-prometheus-stack.yaml`](apps/kube-prometheus-stack.yaml) |
| | Prometheus | v3.15.1 | incluido en el chart |
| | Alertmanager | v0.34.2 | incluido en el chart |
| | Grafana | 13.3.0 | incluido en el chart |
| **Logs y trazas** | OpenSearch | 3.9.0 (chart 3.9.0) | [`apps/opensearch.yaml`](apps/opensearch.yaml) |
| | OpenSearch Dashboards | 3.9.0 (chart 3.9.0) | [`apps/opensearch-dashboards.yaml`](apps/opensearch-dashboards.yaml) |
| | Fluent Bit | 5.1.2 (chart 0.58.2) | [`logging/fluent-bit/values.yaml`](logging/fluent-bit/values.yaml) |
| | Jaeger | 2.22.0 | [`logging/jaeger/`](logging/jaeger/) |

Las imágenes de la tienda (`obeedt/devops-*`) no tienen versión fija aquí: su
etiqueta es el SHA del commit y la cambia el pipeline en
`tienda/*/kustomization.yaml`.

## Cómo reproducirlo

### Lo que se necesita

- 4 VMs con Rocky Linux 10.2 (tamaños en [`cluster/README.md`](cluster/README.md));
  el control plane con un **segundo disco de 20 GB** para el NFS.
- Una cuenta de **Tailscale** con los 4 nodos en la misma tailnet.
- Cuentas de **GitHub** (los dos repos), **Docker Hub** y un **bot de Telegram**
  creado con @BotFather y agregado a un grupo.

### 1. Clúster

Todo con Ansible, desde k8s-cp. Los pasos completos están en
[`cluster/README.md`](cluster/README.md); en resumen:

```bash
sudo bash ./00-tailscale-bootstrap.sh k8s-cp   # en cada VM, con su nombre
ansible all -m ansible.builtin.ping            # con las 4 IPs en inventario.ini
ansible-playbook site.yml                      # instala y une los 4 nodos
sudo bash ./verificar-red.sh                   # red de pods entre nodos
```

Resultado: `kubectl get nodes` con los 4 nodos en `Ready`.

### 2. Adaptar el repositorio (solo si es otro clúster u otra cuenta)

| Qué | Dónde |
|---|---|
| IP de k8s-w1 en los hosts `*.100.103.221.107.nip.io` | `grep -rl 100.103.221.107 .` |
| URL de los repos en las Applications | `apps/*.yaml` |
| Usuario de Docker Hub (`obeedt`) | `tienda/*/` y el pipeline del repo app |
| Chat ID del grupo de Telegram | [`monitoring/alertmanager/telegram.yaml`](monitoring/alertmanager/telegram.yaml) |

### 3. Argo CD y el app-of-apps

Es lo único que se instala a mano; después, todo llega por Git. En k8s-cp:

```bash
git clone https://github.com/obeedt/equipoEmpiroso-gitops.git && cd equipoEmpiroso-gitops
helm repo add argo https://argoproj.github.io/argo-helm && helm repo update
helm install argocd argo/argo-cd --version 10.18.0 -n argocd --create-namespace \
  -f plataforma/argocd/values.yaml
kubectl apply -f apps/root.yaml
```

`root` crea las demás Applications. La Application `namespaces` crea
`tienda`, `monitoring` y `logging`; `ci` lo crea la Application `ci` desde el
repo app. Contraseña inicial de Argo CD:
`kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d`.

### 4. Secrets (cifrados con Sealed Secrets)

Los 7 Secrets ya están en Git como **SealedSecrets**: cifrados, y solo el
controlador del clúster los puede descifrar. En Git no hay ningún Secret real.

- **Con el respaldo de la llave privada** (se guarda fuera de Git), basta con
  restaurarla; Argo CD y el controlador crean los 7 Secrets solos:
  ```bash
  kubectl apply -f llave-sealed-secrets.yaml
  kubectl -n kube-system delete pod -l app.kubernetes.io/name=sealed-secrets
  ```
- **Sin la llave** (u otras cuentas), se crean a mano con los comandos de la
  tabla y se vuelven a cifrar con `plataforma/sealed-secrets/sellar.sh`, como
  explica [`docs/09-sealed-secrets.md`](docs/09-sealed-secrets.md), sección 8.

| Namespace | Secrets | Comandos para crearlos a mano |
|---|---|---|
| `tienda` | `postgres-admin`, `postgres-app` | [`tienda/README.md`](tienda/README.md) |
| `monitoring` | `grafana-admin`, `telegram-bot` | [`monitoring/README.md`](monitoring/README.md) |
| `ci` | `dockerhub`, `github-gitops`, `github-webhook` | [`equipoEmpiroso-app/tekton/README.md`](https://github.com/obeedt/equipoEmpiroso-app/blob/main/tekton/README.md) |

Los pods que los usan esperan en `CreateContainerConfigError` hasta que el
Secret existe y luego arrancan solos; no hace falta reiniciar nada.

### 5. Webhook de CI

```bash
# En k8s-w3: publica solo el EventListener (NodePort 30880) por HTTPS
sudo tailscale funnel --bg --https=443 http://127.0.0.1:30880
```

En GitHub, repo **app** → Settings → Webhooks: la URL del Funnel, tipo
`application/json`, evento *push* y el mismo secreto de `github-webhook`.
Detalle y justificación en [`docs/06-tekton.md`](docs/06-tekton.md), sección 7.

### 6. Comprobar que todo quedó

```bash
kubectl get nodes                                   # 4 Ready
kubectl -n argocd get applications                  # 24 Synced / Healthy
kubectl get pvc -A                                  # todos Bound
kubectl -n tienda get deploy,sts                    # frontend 2/2, svc-eventos 2/2, postgres 1/1
kubectl -n ci get pipelineruns                      # tras un push al repo app: Succeeded
```

Y en el navegador: la tienda, Prometheus → Status → Targets (todos UP),
Grafana → carpeta Boletera, OpenSearch Dashboards → "Errores de la tienda" y
Jaeger. Para que los dashboards tengan datos, el generador de tráfico se
enciende como explica [`tienda/README.md`](tienda/README.md#generador-de-tráfico-trafico).

## Estado

| Etapa | Estado |
|---|---|
| 1 · Clúster de 4 nodos | ✅ Listo · [documentación](cluster/docs/01-cluster-desde-cero.md) |
| 2 · Argo CD (app-of-apps) | ✅ Listo · [documentación](docs/02-argocd.md) |
| 3 · Ingress y StorageClasses | ✅ Listo · [documentación](docs/03-ingress-y-almacenamiento.md) |
| 4 · PostgreSQL (StatefulSet + NFS) | ✅ Listo · [documentación](docs/04-postgresql.md) |
| 5 · Microservicios de la tienda | ✅ Listo · [documentación](docs/05-microservicios.md) |
| 6 · CI con Tekton (webhook por Tailscale Funnel) | ✅ Listo · [documentación](docs/06-tekton.md) |
| 7 · Monitoreo y alertas (Prometheus, Grafana, Telegram) | ✅ Listo · [documentación](docs/07-monitoreo-y-alertas.md) |
| 8 · Logs y trazas (Fluent Bit, OpenSearch, Jaeger) | ✅ Listo · [documentación](docs/08-logs-y-trazas.md) |
| 9 · Sealed Secrets: los Secrets cifrados en Git (punto extra) | ✅ Listo · [documentación](docs/09-sealed-secrets.md) |

Lo que sigue después de cumplir los rubros: [mejoras siguientes](docs/mejoras.md).

## Accesos

Solo desde equipos conectados a la tailnet del equipo:

| Aplicación | URL |
|---|---|
| **Tienda** | http://tienda.100.103.221.107.nip.io |
| Argo CD | http://argocd.100.103.221.107.nip.io |
| Tekton Dashboard (solo lectura) | http://tekton.100.103.221.107.nip.io |
| Grafana | http://grafana.100.103.221.107.nip.io |
| Prometheus | http://prometheus.100.103.221.107.nip.io |
| Alertmanager | http://alertmanager.100.103.221.107.nip.io |
| OpenSearch Dashboards (logs) | http://opensearch.100.103.221.107.nip.io |
| Jaeger (trazas) | http://jaeger.100.103.221.107.nip.io |

## Equipo

| Integrante | Rol |
|---|---|
| Obed Torres Pimentel | Plataforma / CD + SRE / Observabilidad |
| Héctor Saul Hernández Saldívar | Desarrollo / CI |
