# evidencias

Capturas de pantalla de que cada parte de la plataforma funciona, ordenadas por
rubro. Las de CI y CD del 18 de noviembre siguen un mismo cambio de punta a punta:
el commit de Tekton, la imagen en Docker Hub y el despliegue en Argo CD llevan el
mismo SHA, `0995a4d`.

## Clúster

| Captura | Qué muestra |
|---|---|
| [01](01-cluster-nodos-ready.png) | `kubectl get nodes -o wide`: los 4 nodos `Ready`, Kubernetes 1.37.2, con su IP de Tailscale |
| [02](02-cluster-ansible-segunda-corrida-changed0.png) | Segunda corrida de Ansible: nada cambia (`changed=0`) y los 4 nodos `Ready` |
| [03](03-cluster-verificar-red-pods-y-dns.png) | `verificar-red.sh`: pods entre cada par de workers (MTU 1230) y DNS interno |
| [04](04-cluster-verificar-red-tailscale-directo.png) | `verificar-red.sh`: salida a internet, conexión directa de Tailscale entre nodos y «12 correctas, 0 fallidas» |
| [05](05-cluster-traefik-storageclasses-ingress.png) | Traefik corriendo, StorageClasses `nfs` (por defecto) y `local-path`, e Ingress con nip.io |

## Base de datos y persistencia

| Captura | Qué muestra |
|---|---|
| [06](06-bd-borrar-pod-y-el-pedido-sigue.png) | Se borra `postgres-0`, vuelve con el mismo volumen, el pedido sigue ahí y el PVC está `Bound` en `nfs` |

## CI con Tekton

| Captura | Qué muestra |
|---|---|
| [07](07-ci-pipelinerun-exitoso.png) | PipelineRun `Succeeded` con sus tareas en verde |
| [08](08-ci-pipelinerun-por-webhook.png) | PipelineRun disparado por el webhook de GitHub (`push-a-main`) |
| [09](09-ci-commit-de-tekton-en-gitops.png) | Commit de Tekton CI en este repo: `ci: desplegar 0995a4d en svc-eventos` |
| [10](10-ci-docker-hub-tag-sha.png) | La imagen en Docker Hub con la etiqueta `0995a4d`, el SHA del commit |

## CD con Argo CD

| Captura | Qué muestra |
|---|---|
| [11](11-cd-argocd-svc-eventos-synced-al-commit-de-tekton.png) | `svc-eventos` `Synced` / `Healthy` al commit de Tekton, con sincronización automática |
| [12](12-cd-argocd-applications-1.png), [13](13-cd-argocd-applications-2.png), [14](14-cd-argocd-applications-3.png) | Las 24 Applications en `Synced` / `Healthy` |

## Monitoreo

| Captura | Qué muestra |
|---|---|
| [15](15-monitoreo-prometheus-targets-up-1.png), [16](16-monitoreo-prometheus-targets-up-2.png) | Prometheus: los 36 targets en `UP`, incluido un ServiceMonitor por microservicio |
| [17](17-monitoreo-grafana-infraestructura.png) | Dashboard de infraestructura: nodos, pods, reinicios, disco del NFS, PVC, CPU y memoria |
| [18](18-monitoreo-grafana-negocio.png) | Dashboard de negocio: boletos vendidos y % vendido por evento |
| [19](19-monitoreo-grafana-aplicacion-1.png), [20](20-monitoreo-grafana-aplicacion-2.png) | Dashboard de aplicación: peticiones/s, errores 5xx, latencia p95 y códigos HTTP |
| [21](21-monitoreo-grafana-cicd.png) | Dashboard de CI/CD: Applications de Argo CD y PipelineRuns de Tekton |
| [22](22-monitoreo-grafana-node-exporter-full.png) | Node Exporter Full (de la comunidad): hardware de cada nodo |

## Alertamiento

| Captura | Qué muestra |
|---|---|
| [23](23-alertas-prometheus-alerts.png) | Las reglas de la PrometheusRule en Prometheus → Alerts |
| [24](24-alertas-grafana-errores-5xx.png) | Errores 5xx por arriba de la línea del 5 % al provocar la falla |
| [25](25-alertas-telegram-errores5xx-y-resuelta.png) | Telegram: `Errores5xxAltos` con severidad, namespace y servicio, y su mensaje de resuelta |
| [26](26-alertas-telegram-evento-casi-agotado.png) | Telegram: la alerta de negocio `EventoCasiAgotado` (más del 90 % vendido) |

## Logs y trazas

| Captura | Qué muestra |
|---|---|
| [27](27-logs-opensearch-errores-de-svc-eventos.png) | OpenSearch: `nivel:ERROR and servicio:svc-eventos`, con el `trace_id` de cada log |
| [28](28-trazas-jaeger-pedido-de-punta-a-punta.png) | Jaeger: la traza de un pedido, frontend → svc-ordenes → PostgreSQL, con el tiempo de cada tramo |
| [29](29-trazas-jaeger-error-en-svc-eventos.png) | Jaeger: la traza de un error, con el tramo de `svc-eventos` en rojo |
