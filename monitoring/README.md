# monitoring

Monitoreo y alertas, en el namespace `monitoring` y en **k8s-w3** (rol
`metricas`). Los instalan dos Applications de Argo CD:

| Application | Qué instala | Origen |
|---|---|---|
| `kube-prometheus-stack` | Prometheus, Alertmanager, Grafana, Prometheus Operator, kube-state-metrics y node-exporter (en los 4 nodos) | chart `kube-prometheus-stack` **92.18.0** + [`kube-prometheus-stack/values.yaml`](kube-prometheus-stack/values.yaml) |
| `monitoring` | Lo propio de la boletera (esta carpeta, con Kustomize) | [`kustomization.yaml`](kustomization.yaml) |

| Carpeta | Qué es |
|---|---|
| [`servicemonitors/`](servicemonitors/) | Un **ServiceMonitor** por microservicio: Prometheus lee su `/metrics` cada 15 s. Además, la plataforma de CI/CD: **PodMonitor** de Argo CD y **ServiceMonitor** del controlador de Tekton |
| [`reglas/`](reglas/) | **PrometheusRule** con las 6 alertas: microservicio caído, pod reiniciándose, nodo NotReady, disco arriba de 80 % (nodos y NFS), errores 5xx arriba de 5 % y evento con más de 90 % vendido |
| [`alertmanager/`](alertmanager/) | **AlertmanagerConfig**: envía esas 6 alertas, y su resolución, al grupo de Telegram |
| [`dashboards/`](dashboards/) | Los dashboards de Grafana en JSON (carpeta "Boletera"): **infraestructura**, **aplicación** y **negocio**, los 3 que pide el proyecto, más **CI/CD** (Argo CD y Tekton). En la carpeta "Comunidad", **Node Exporter Full** (ID 1860, revisión 46, sin modificar) |

| Componente | Versión |
|---|---|
| Prometheus / Alertmanager | v3.15.1 / v0.34.2 |
| Prometheus Operator | v0.94.2 |
| Grafana | 13.3.0 |
| kube-state-metrics / node-exporter | v2.20.0 / v1.12.1 |

Los paneles de peticiones, errores y latencia solo cuentan tráfico de
clientes (no `/health` ni `/metrics`). Para probarlos sin navegar la tienda a
mano está el generador de tráfico de [`tienda/trafico`](../tienda/trafico/),
apagado por defecto:

```bash
kubectl -n tienda create job trafico-$(date +%H%M) --from=cronjob/trafico   # 20 min de tráfico
```

## Accesos (solo desde la tailnet)

| Aplicación | URL |
|---|---|
| Grafana | http://grafana.100.103.221.107.nip.io |
| Prometheus | http://prometheus.100.103.221.107.nip.io |
| Alertmanager | http://alertmanager.100.103.221.107.nip.io |

## Secrets (cifrados en Git con Sealed Secrets)

> **Desde la etapa 9 van cifrados en Git** con Sealed Secrets (`secretos/*-sealedsecret.yaml`): con la llave del controlador, Argo CD los crea solos. Los comandos de abajo sirven para crearlos a mano sin la llave; después se cifran con `sellar.sh`. Ver [`docs/09-sealed-secrets.md`](../docs/09-sealed-secrets.md).

Sin la llave, se crean una vez, a mano, en k8s-cp:

```bash
# Contraseña de Grafana (usuario admin)
read -rsp "Contraseña para Grafana: " P; echo
kubectl -n monitoring create secret generic grafana-admin \
  --from-literal=admin-user=admin --from-literal=admin-password="$P"; unset P

# Token del bot de Telegram (lo da @BotFather)
read -rsp "Token del bot: " T; echo
kubectl -n monitoring create secret generic telegram-bot --from-literal=token="$T"; unset T
```

El chat ID del grupo sí está en `alertmanager/telegram.yaml`: sin el token no
sirve para enviar mensajes.

Documentación completa de la etapa:
[`docs/07-monitoreo-y-alertas.md`](../docs/07-monitoreo-y-alertas.md).
