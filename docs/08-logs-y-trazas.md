# Etapa 8 · Logs centralizados y trazas distribuidas

Proyecto 3 · Boletera de conciertos · DevOps 2026
Rol: SRE / Observabilidad · 1 de diciembre de 2026

Esta etapa completa la observabilidad y cubre el rubro **Logs y trazas**.
Además de las métricas de la etapa 7, ahora se puede ver qué pasó en cada
petición:

- **Fluent Bit** recoge los logs JSON de todos los pods y los guarda en **OpenSearch**.
- **OpenSearch Dashboards** sirve para buscarlos y filtrarlos.
- **Jaeger** recibe las trazas de OpenTelemetry de los 4 microservicios, también las guarda en OpenSearch y muestra el recorrido de cada petición con el tiempo de cada tramo.
- Un **`trace_id`** une todo. Está en cada log, en cada traza y en la página de error que ve el cliente, y permite saltar de uno a otro con un clic.

Es el stack asignado al proyecto 3: **Fluent Bit → OpenSearch, Jaeger con
almacenamiento en OpenSearch, consultados en OpenSearch Dashboards y Jaeger
UI**. Todo se instala por GitOps desde `logging/`.

---

## Índice

1. [Resultado](#1-resultado)
2. [Versiones y compatibilidad](#2-versiones-y-compatibilidad)
3. [Arquitectura](#3-arquitectura)
4. [Archivos de esta etapa](#4-archivos-de-esta-etapa)
5. [OpenSearch y OpenSearch Dashboards](#5-opensearch-y-opensearch-dashboards)
6. [Fluent Bit: dos índices de logs](#6-fluent-bit-dos-índices-de-logs)
7. [Jaeger](#7-jaeger)
8. [Configuración automática de OpenSearch](#8-configuración-automática-de-opensearch)
9. [Los servicios: una sola variable](#9-los-servicios-una-sola-variable)
10. [Verificación y pruebas del rubro](#10-verificación-y-pruebas-del-rubro)
11. [Cómo consultar logs y trazas](#11-cómo-consultar-logs-y-trazas)
12. [Guion de la demo 3 (logs y trazas)](#12-guion-de-la-demo-3-logs-y-trazas)
13. [Nuestro stack frente a los de otros equipos](#13-nuestro-stack-frente-a-los-de-otros-equipos)
14. [Cómo reproducir esta etapa](#14-cómo-reproducir-esta-etapa)
15. [Rubro de logs y trazas: qué queda cubierto](#15-rubro-de-logs-y-trazas-qué-queda-cubierto)
16. [Evidencias](#16-evidencias)

---

## 1. Resultado

```
$ kubectl -n argocd get applications opensearch opensearch-dashboards fluent-bit logging
NAME                    SYNC STATUS   HEALTH STATUS
opensearch              Synced        Healthy
opensearch-dashboards   Synced        Healthy
fluent-bit              Synced        Healthy
logging                 Synced        Healthy

$ kubectl -n logging get pods -o wide
fluent-bit-…  (×4)                       1/1  Running  k8s-cp, k8s-w1, k8s-w2, k8s-w3
jaeger-…                                 1/1  Running  k8s-w2
opensearch-cluster-master-0              1/1  Running  k8s-w2
opensearch-dashboards-…                  1/1  Running  k8s-w2
configurar-opensearch-…                  0/1  Completed  (Job: termina al configurar)

$ curl -s localhost:9200/_cat/indices/boletera-*,cluster-*?v     # (dentro del pod de OpenSearch)
health index                              docs.count store.size
green  boletera-logs-2026.12.01                 3490        2mb
green  cluster-logs-2026.12.01                   539      2.9mb
green  boletera-jaeger-span-2026-12-01        236396      9.8mb
green  boletera-jaeger-service-2026-12-01         55     44.6kb
…  (un índice de cada tipo por día)
```

| Qué | Resultado |
|---|---|
| OpenSearch | ✅ Clúster en **verde**, versión 3.9.0 |
| Logs de la tienda | ✅ Llegan con su JSON convertido en campos: `nivel`, `servicio`, `mensaje`, `trace_id`, `ruta`, `codigo`, `duracion_ms`, más pod y nodo |
| Trazas | ✅ Jaeger recibe de los 4 servicios (`frontend`, `svc-eventos`, `svc-reservaciones`, `svc-ordenes`) y, desde la clase 3, también del pipeline de Tekton (sección 7.1) |
| **Traza de un pedido** | ✅ `POST /pagar`: frontend → svc-ordenes → 7 consultas a PostgreSQL, 267 ms en total (sección 10.2) |
| **Filtrar logs ERROR de un servicio** | ✅ `nivel:ERROR and servicio:svc-eventos` en la búsqueda guardada "Errores de la tienda" (sección 10.3) |
| **De un log a su traza** | ✅ Clic en el `trace_id` del log abre la traza en Jaeger, con el tramo que falló en rojo (sección 10.3) |
| Retención de 7 días | ✅ Los índices del 19 al 23 de noviembre ya no existen: la política los borró sola |

Accesos (solo desde la tailnet):

| Aplicación | URL |
|---|---|
| OpenSearch Dashboards (logs) | http://opensearch.100.103.221.107.nip.io |
| Jaeger UI (trazas) | http://jaeger.100.103.221.107.nip.io |

---

## 2. Versiones y compatibilidad

| Componente | Versión | Por qué esa |
|---|---|---|
| **OpenSearch** (chart `opensearch`) | **3.9.0** (chart 3.9.0, 29 sep 2026) | Serie actual; la 2.x solo recibe parches |
| **OpenSearch Dashboards** | **3.9.0** (chart 3.9.0) | Debe ser la misma versión que OpenSearch |
| **Fluent Bit** (chart `fluent-bit`) | **5.1.2** (chart 0.58.2, 10 sep 2026) | Trae la salida `opensearch` nativa |
| **Jaeger** | **2.22.0** (6 oct 2026) | Jaeger v2, construido sobre el OpenTelemetry Collector. La demo oficial de Jaeger usa OpenSearch 3.7 desde la v2.21: la serie 3 está soportada |
| busybox (initContainer de OpenSearch) | 1.37.0 | El chart usaba `latest`; se fija una versión |
| curl (Job de configuración) | `curlimages/curl:8.17.0` | Imagen mínima con `sh` y `curl` |

Las 5 imágenes se descargan por el espejo `mirror.gcr.io` (etapa 3). La de
Fluent Bit se toma de Docker Hub (`docker.io/fluent/fluent-bit`), porque la de
`cr.fluentbit.io` pide autenticación.

Fuentes:
[OpenSearch](https://github.com/opensearch-project/OpenSearch/releases) ·
[helm-charts de OpenSearch](https://github.com/opensearch-project/helm-charts/releases) ·
[Fluent Bit](https://github.com/fluent/fluent-bit/releases) ·
[Jaeger](https://github.com/jaegertracing/jaeger/releases)

---

## 3. Arquitectura

```mermaid
flowchart LR
  subgraph nodos["Los 4 nodos"]
    POD[Pods de la tienda<br/>logs JSON en stdout] --> FB[Fluent Bit<br/>DaemonSet]
  end
  subgraph w2["k8s-w2 · namespace logging"]
    OS[(OpenSearch 3.9<br/>20 GiB local-path)]
    OSD[OpenSearch Dashboards]
    JG[Jaeger 2.22<br/>OTLP + UI]
  end
  FB -- boletera-logs-*<br/>cluster-logs-* --> OS
  SVC[frontend · svc-eventos<br/>svc-reservaciones · svc-ordenes] -- OTLP/HTTP :4318 --> JG
  JG -- boletera-jaeger-span-* --> OS
  OSD --> OS
  OSD <-. trace_id .-> JG
```

| Pieza | Dónde | Memoria en uso |
|---|---|---|
| OpenSearch | k8s-w2 | 1.6 GiB (heap de 1 GiB + memoria del sistema para leer índices) |
| OpenSearch Dashboards | k8s-w2 | 315 MiB |
| Jaeger | k8s-w2 | 40 MiB |
| Fluent Bit | los 4 nodos | 18–44 MiB cada uno |

k8s-w2 conserva ~2.1 GiB disponibles. El nodo se eligió en la etapa 1 por
el rol `logs`, justo para que OpenSearch, lo que más memoria usa, no compita
con la tienda (k8s-w1) ni con Prometheus (k8s-w3).

---

## 4. Archivos de esta etapa

| Archivo | Qué hace |
|---|---|
| [`apps/opensearch.yaml`](../apps/opensearch.yaml) | Application: chart `opensearch` 3.9.0 + `logging/opensearch/values.yaml`. |
| [`apps/opensearch-dashboards.yaml`](../apps/opensearch-dashboards.yaml) | Application de Dashboards. |
| [`apps/fluent-bit.yaml`](../apps/fluent-bit.yaml) | Application de Fluent Bit. |
| [`apps/logging.yaml`](../apps/logging.yaml) | Application de `logging/` (Jaeger y la configuración). |
| [`logging/opensearch/values.yaml`](../logging/opensearch/values.yaml) | Un nodo, memoria, volumen, sin plugin de seguridad y la plantilla al arrancar (sección 5). |
| [`logging/opensearch-dashboards/values.yaml`](../logging/opensearch-dashboards/values.yaml) | Conexión a OpenSearch e Ingress. |
| [`logging/fluent-bit/values.yaml`](../logging/fluent-bit/values.yaml) | Entradas, filtros y salidas (sección 6). |
| [`logging/kustomization.yaml`](../logging/kustomization.yaml) | Une Jaeger y el Job; genera sus ConfigMaps. |
| [`logging/jaeger/`](../logging/jaeger/) | `config.yaml` (configuración de Jaeger), `ui.json` (enlace a los logs) y `jaeger.yaml` (Deployment, Service e Ingress). |
| [`logging/configuracion/`](../logging/configuracion/) | El Job `configurar-opensearch`, su script y los JSON que aplica (sección 8). |
| [`plataforma/tekton/pipelines/kustomization.yaml`](../plataforma/tekton/pipelines/kustomization.yaml) | `config-tracing`: Tekton envía las trazas de sus ejecuciones a Jaeger (sección 7.1). |
| `tienda/<servicio>/config.env` | `OTEL_EXPORTER_OTLP_ENDPOINT` hacia Jaeger en los 4 servicios (sección 9). |
| [`docs/mejoras.md`](mejoras.md) | Lo que sigue después de cumplir los rubros, empezando por la seguridad de OpenSearch. |

---

## 5. OpenSearch y OpenSearch Dashboards

| Decisión (`logging/opensearch/values.yaml`) | Para qué |
|---|---|
| `singleNode: true` | Un solo nodo de OpenSearch: el clúster no tiene memoria para tres, y el proyecto no pide alta disponibilidad. |
| `nodeSelector: boletera.io/logs` | En k8s-w2 (sección 3). |
| Heap de 1 GiB (`-Xms1g -Xmx1g`), límite del contenedor 2 GiB | La recomendación de OpenSearch: la mitad de la memoria para el heap y la otra mitad para que el sistema lea los índices. |
| Volumen `local-path` de 20 GiB | Datos persistentes en PVC, como pide el proyecto, en el disco de k8s-w2 (rápido y sin pasar por la red). |
| **Sin plugin de seguridad** (`DISABLE_SECURITY_PLUGIN`, `protocol: http`) | Igual que Prometheus y Alertmanager: solo lo alcanzan los pods del clúster y, por Dashboards, los equipos de la tailnet. Evita certificados y contraseñas en 4 componentes y reduce lo que puede fallar en la demo. Activarlo es la primera de las [mejoras siguientes](mejoras.md). |
| `sysctlInit` apagado | `vm.max_map_count=262144`, que OpenSearch necesita, ya lo pone el playbook 01 del clúster en todos los nodos. |
| **Plantilla de índices al arrancar** (`postStart`) | Mientras ese paso no termina, el pod no está listo y el Service no le manda tráfico. Así el primer índice de cada día nace con los tipos correctos (sección 8). |
| busybox `1.37.0` en el initContainer | Versión fija en lugar de `latest`. |

**OpenSearch Dashboards** se conecta a `http://opensearch-cluster-master:9200`,
corre sin su plugin de seguridad y se publica por Traefik en
`opensearch.100.103.221.107.nip.io`.

**1 shard y sin réplicas.** Con un solo nodo, una réplica nunca se puede
asignar y el índice quedaría en amarillo para siempre. Por eso la plantilla, la
configuración de Jaeger y el Job dejan todos los índices sin réplicas, también
los internos del plugin de retención. El clúster está en **verde**.

---

## 6. Fluent Bit: dos índices de logs

Fluent Bit corre como **DaemonSet en los 4 nodos**, también en el control
plane, y lee los archivos de log de los contenedores (`/var/log/containers`).

```
/var/log/containers/*_tienda_*.log  ──► tag tienda.*  ──► JSON → campos ──► boletera-logs-AAAA.MM.DD
/var/log/containers/*.log           ──► tag kube.*    ──► texto en "log" ─► cluster-logs-AAAA.MM.DD
   (sin tienda ni logging)
```

| Decisión (`logging/fluent-bit/values.yaml`) | Para qué |
|---|---|
| **Dos entradas y dos índices** | Los logs de la tienda se convierten en campos (`Merge_Log On`): se puede filtrar por `nivel`, `servicio` o `trace_id`. Los del resto del clúster quedan como texto. Separados, los formatos de cada aplicación (Argo CD, Tekton, Prometheus…) no chocan con los tipos de campo de la tienda. |
| Filtro `kubernetes` | Agrega a cada log el pod, el namespace, el contenedor y el nodo. Sin etiquetas ni anotaciones, para no llenar los índices de campos. |
| No se leen los logs de `logging` | Fluent Bit no se lee a sí mismo: si OpenSearch fallara, sus propios mensajes de error volverían a OpenSearch en un ciclo. |
| `DB` en `/var/log/fluent-bit-*.db` | Recuerda hasta dónde leyó cada archivo; al reiniciar no reenvía todo. |
| Salida `opensearch` con `Logstash_Format` | Un índice por día (`<prefijo>-AAAA.MM.DD`), que es lo que borra la política de retención. |
| `Suppress_Type_Name On` | OpenSearch 2+ ya no acepta el campo `_type` en las peticiones. |
| Tolerancia al taint del control plane | k8s-cp también tiene pods que escriben logs. |
| Imagen `docker.io/fluent/fluent-bit:5.1.2` | La de `cr.fluentbit.io` pide autenticación; esta baja por el espejo. |

Antes de subirla, la configuración se probó con el propio Fluent Bit
(`--dry-run`): `configuration test is successful`.

> **Problema que se presentó (1 de diciembre):** durante un rato sin DNS
> (la laptop, donde corre CoreDNS, se suspendió), Alertmanager no pudo enviar
> a Telegram y registró los errores con la URL de la API, que incluye el token
> del bot; esos logs llegaron a `cluster-logs`. Se resolvió revocando el token
> con @BotFather, cifrando el nuevo con Sealed Secrets, borrando los 237
> documentos afectados y agregando un filtro Lua en Fluent Bit que reemplaza
> cualquier token de bot por `bot***` antes de guardarlo.

---

## 7. Jaeger

Jaeger v2 es **un solo proceso** que recibe las trazas por **OTLP** (gRPC 4317
y HTTP 4318), las guarda en OpenSearch y sirve la UI (16686). Se instala con
manifiestos propios (`logging/jaeger/`), no con chart: su configuración, un
archivo del estilo del OpenTelemetry Collector, queda a la vista en
`config.yaml`.

| Decisión (`logging/jaeger/config.yaml`) | Para qué |
|---|---|
| Basada en `cmd/jaeger/config-opensearch.yaml` de Jaeger v2.22.0 | La configuración de ejemplo oficial para OpenSearch. |
| `index_prefix: boletera` | Índices `boletera-jaeger-span-AAAA-MM-DD`, junto a los de logs; la política de retención los incluye. |
| 1 shard, sin réplicas, un índice por día | Igual que los logs (sección 5). |
| Sin almacenamiento de archivo ni de métricas | No se usan; la parte de métricas la cubre Prometheus. |
| `ui.json` con un enlace por traza | "**Ver los logs de esta traza en OpenSearch**": abre Discover filtrado por el `trace_id`. |
| ConfigMap con hash en el nombre | Al cambiar la configuración, Jaeger se reinicia solo. |
| Sin root, sistema de archivos de solo lectura, límite de 512 MiB | Mínimos privilegios. Usa 40 MiB. |
| `readinessProbe` en `/status` | Solo recibe tráfico cuando ya se conectó a OpenSearch. |

La configuración se validó antes de subirla con el comando del propio Jaeger
(`jaeger validate`).

**Nota:** Jaeger 2.22 ya no publica la API antigua (`/api/services`); la UI usa
la nueva (`/api/v3/...`). Para consultas desde la terminal:
`curl http://jaeger.100.103.221.107.nip.io/api/v3/services`.

### 7.1 Trazas del pipeline de Tekton (añadido de la clase 3)

En la clase 3 se configuró Tekton para enviar sus trazas al backend de
trazas, y así ver cada ejecución del pipeline como una cascada. Se añadió al
proyecto con el mismo Jaeger que usa la tienda. Es un parche de 2 líneas en
`plataforma/tekton/pipelines/kustomization.yaml`, sobre el ConfigMap
`config-tracing` de Tekton:

```yaml
enabled: "true"
endpoint: "http://jaeger.logging.svc:4318/v1/traces"     # OTLP/HTTP, como los servicios
```

Tekton 1.18 envía estas trazas de forma nativa. Si Jaeger no respondiera, los
pipelines corren igual: solo se pierden sus trazas.

**Comprobado:** en Jaeger aparecieron 2 servicios nuevos,
**`pipelinerun-reconciler`** y **`taskrun-reconciler`**, y ya son 7 en total.
La traza de un PipelineRun disparado por un push (19.6 s, 857 tramos) muestra
cómo el controlador de Tekton revisa el PipelineRun y crea y sigue cada
TaskRun. Ahora las trazas de la tienda y las de su pipeline de CI están en el
mismo lugar.

Para verlas: Jaeger → Service **`pipelinerun-reconciler`** → *Find Traces*.

**Jaeger en Grafana.** En la clase también se agregó el backend de trazas como
data source de Grafana. Aquí se probó y no se incluyó: desde **Jaeger 2.21**
ya no existe la API que usa el data source de Jaeger de Grafana 13.3 (la
prueba dio `404 Not Found`). Las trazas se consultan en **Jaeger UI**, como
pide el proyecto para el stack del proyecto 3.

---

## 8. Configuración automática de OpenSearch

Todo lo que normalmente se hace a mano en OpenSearch y Dashboards lo hace un
**Job** de Kubernetes, `configurar-opensearch`. Es un *hook* `PostSync` de Argo
CD: corre después de cada sincronización de la Application `logging`. Cada
paso crea o reemplaza, así que se puede repetir sin problema.

| Paso | Qué deja configurado |
|---|---|
| 1. Plantilla de índices `logs-boletera` | `boletera-logs-*` y `cluster-logs-*`: 1 shard, sin réplicas, y `nivel`, `servicio`, `trace_id`, `span_id`, `logger` como **keyword** (filtros exactos y gráficas por servicio) |
| 2. Política ISM `retencion-7-dias` | Borra los índices de logs y trazas **a los 7 días**, igual que Prometheus. Se aplica sola a cada índice nuevo |
| 3. Índices existentes | La política también para los que ya existían, y sin réplicas los internos del plugin (`.opendistro-ism-config` y su historial diario) |
| 4. Index patterns `boletera-logs-*` y `cluster-logs-*` | Con `@timestamp` como campo de tiempo y con la **lista de campos** leída de los índices reales. En `boletera-logs-*`, el campo **`trace_id` es un enlace** a `jaeger.…/trace/<id>` |
| 5. Búsqueda guardada **"Errores de la tienda"** | `nivel:ERROR`, con las columnas servicio, mensaje y trace_id |
| 6. Ajustes de Dashboards | `boletera-logs-*` como predeterminado y la hora de México |

Tres decisiones de esta configuración:

- **La plantilla la crea también OpenSearch al arrancar.** Fluent Bit empieza a escribir en cuanto OpenSearch responde. Si el primer índice del día se creara antes que la plantilla, sus campos quedarían como texto. Con el `postStart` de la sección 5, la plantilla existe antes de que el pod reciba tráfico.
- **Los index patterns llevan su lista de campos.** Sin ella, Discover no encuentra `@timestamp` y muestra todos los campos con tipo desconocido. El Job espera a que Fluent Bit haya creado el primer índice y guarda sus campos: hoy son 63 en `boletera-logs-*` y 34 en `cluster-logs-*`.
- **Todo está en Git** (`logging/configuracion/`): la configuración de Dashboards no depende de clics que se pierdan si se reinstala.

```bash
kubectl -n logging logs job/configurar-opensearch      # termina con "Configuración lista."
```

El Job queda en `0/1 Completed`: así se ve un Job que terminó bien.

---

## 9. Los servicios: una sola variable

Los 4 microservicios ya estaban instrumentados con OpenTelemetry desde la
etapa 5: FastAPI, psycopg (cada consulta SQL es un tramo) y httpx (propaga
`traceparent` entre servicios). Solo faltaba decirles a dónde enviar. En los 4
`tienda/<servicio>/config.env`:

```
OTEL_EXPORTER_OTLP_ENDPOINT=http://jaeger.logging:4318
```

Como la configuración tiene hash en el nombre (etapa 7), el commit reinició los
pods solos. **No se tocó código.** Es lo que pide el proyecto: cambiar de
Jaeger a Tempo u otro backend OTLP solo cambiaría esa línea.

Las peticiones de `/health` y `/metrics` no generan trazas: el código las
excluye, porque son de Kubernetes y de Prometheus, no de clientes.

---

## 10. Verificación y pruebas del rubro

### 10.1 Comandos

```bash
kubectl -n argocd get applications opensearch opensearch-dashboards fluent-bit logging
kubectl -n logging get pods -o wide
kubectl -n logging exec opensearch-cluster-master-0 -c opensearch -- \
  curl -s "localhost:9200/_cat/indices/boletera-*,cluster-*?v&s=index"
kubectl -n logging exec opensearch-cluster-master-0 -c opensearch -- curl -s localhost:9200/_cluster/health
curl -s http://jaeger.100.103.221.107.nip.io/api/v3/services
```

### 10.2 Traza de un pedido de punta a punta

Compra de 4 boletos de Siddhartha en la tienda, el 1 de diciembre a las
15:47. En Jaeger: Service `frontend`, operación `POST /pagar`.

**Traza `4661be1…`: 267 ms, 2 servicios, 17 tramos.**

| Tramo | Servicio | Tiempo | Qué hace |
|---|---|---|---|
| `POST /pagar` | frontend | 267 ms | La petición del navegador (responde 303 a la confirmación) |
| `POST` | frontend | 240 ms | La llamada a svc-ordenes |
| `POST /ordenes` | svc-ordenes | 197 ms | El pago, en una transacción |
| `SELECT` | svc-ordenes → PostgreSQL | 14.7 ms | Bloquea la reservación (`FOR UPDATE`) y revisa que siga activa |
| `SELECT` | PostgreSQL | 2.5 ms | Bloquea los asientos apartados |
| `INSERT` | PostgreSQL | 42.3 ms | Crea la orden con su total |
| `UPDATE` | PostgreSQL | 10.3 ms | **Marca los asientos como vendidos** |
| `UPDATE` | PostgreSQL | 2.3 ms | Confirma la reservación |
| `SELECT` ×2 | PostgreSQL | 2.9 y 1.4 ms | Lee la orden y sus asientos para la respuesta |

Es lo que pide el proyecto: **"frontend → pedidos → BD con el tiempo de cada
tramo"**. En cada tramo de PostgreSQL, *Tags → `db.statement`* muestra el SQL.

**De la traza a sus logs:** filtrando Discover por ese `trace_id` aparecen los
**5 logs** de la compra, de frontend y de svc-ordenes, entre ellos "Compra
completada" con la orden, el evento, los 4 boletos y el total.

### 10.3 Un error: filtrar sus logs e ir a su traza

Con el generador de tráfico encendido, commit de `ERROR_RATE=0.3` en
`tienda/svc-eventos/config.env`: el 30 % de las peticiones a svc-eventos
responde 500 a propósito.

1. **Filtrar logs ERROR de un servicio.** En Dashboards, búsqueda guardada **"Errores de la tienda"** y `nivel:ERROR and servicio:svc-eventos`. Aparecen los logs `Falla inyectada para la demo` y `GET /eventos 500`.
2. **De un log a su traza.** Los dos logs tienen el `trace_id` `394d48a8e795c4752ccef4cbfaa31ed3`. Un clic en él abre la traza en Jaeger:

   | Tramo | Código |
   |---|---|
   | `frontend GET /` | 503 ❗ |
   | `frontend GET` (llamada a svc-eventos) | 500 ❗ |
   | **`svc-eventos GET /eventos`** | **500 ❗ ← aquí falló** |

   Los tramos con error salen en rojo, con `error: true` y su `http.status_code`.
3. **Lo que vio el cliente.** La tienda mostró **"¡Uy! Algo salió mal"** con el **folio de error `394d48a8e795c4752ccef4cbfaa31ed3`**, el mismo `trace_id`. Con ese folio se encuentra la petición en Jaeger (*Lookup by Trace ID*) y en los logs (`trace_id:<folio>`).

Después, un commit con `ERROR_RATE=0` dejó todo normal. La misma falla disparó
también la alerta `Errores5xxAltos` en Telegram (etapa 7).

---

## 11. Cómo consultar logs y trazas

### OpenSearch Dashboards → Discover

- El index pattern **`boletera-logs-*`** ya está seleccionado; el rango de tiempo se elige arriba a la derecha.
- **Open → "Errores de la tienda"**: solo los errores, con servicio, mensaje y trace_id.
- Campos útiles para la tabla: `servicio`, `nivel`, `mensaje`, `trace_id`.
- Para el resto del clúster: index pattern **`cluster-logs-*`**, por ejemplo `kubernetes.namespace_name:argocd`.

Búsquedas en **DQL** (`and`, `or` y `not` en minúsculas):

| Para ver… | Escribe |
|---|---|
| Errores de un servicio | `nivel:ERROR and servicio:svc-eventos` |
| Todo lo de un servicio | `servicio:svc-ordenes` |
| Peticiones lentas | `duracion_ms > 100` |
| Respuestas con error | `codigo >= 500` |
| Los logs de una petición | `trace_id:394d48a8e795c4752ccef4cbfaa31ed3` |

### Jaeger

- **Search:** elige *Service* (por ejemplo `frontend`) y *Operation* (`POST /pagar`, `POST /carrito`, `GET /`…), y presiona *Find Traces*.
- Para encontrar errores: *Tags* `error=true`.
- **Lookup by Trace ID** (arriba): pega un `trace_id` o el folio de la página de error.
- En una traza, el menú de enlaces lleva a **"Ver los logs de esta traza en OpenSearch"**.

---

## 12. Guion de la demo 3 (logs y trazas)

Es la parte de la demo 3 que sigue a la alerta (etapa 7):

1. Con la falla activa (`ERROR_RATE=0.3`), abrir la tienda hasta que salga **"¡Uy! Algo salió mal"** y mostrar el **folio**.
2. En **OpenSearch Dashboards**, abrir "Errores de la tienda" y agregar `and servicio:svc-eventos`: los errores de ese servicio, cada uno con su `trace_id`.
3. Clic en el `trace_id` → **Jaeger**: el recorrido de esa petición, con el tramo de svc-eventos en rojo y su código 500.
4. En Jaeger, "Ver los logs de esta traza": regreso a los logs de esa misma petición.
5. Para el pedido: una compra en la tienda y su traza `POST /pagar` con las consultas a PostgreSQL y sus tiempos.

**Del cliente al tramo que falló en tres clics**, sin entrar a ningún pod.

---

## 13. Nuestro stack frente a los de otros equipos

El proyecto pide que cada equipo compare su stack con el de otro equipo. A
cada proyecto le tocó uno distinto; el nuestro es el más pesado en memoria y el
más potente para buscar.

| | **Nuestro (proyecto 3)**: Fluent Bit → OpenSearch + Jaeger en OpenSearch | Loki + Tempo (proyectos 1 y 5) |
|---|---|---|
| Cómo guarda los logs | **Indexa el contenido completo** de cada log | Indexa solo etiquetas (servicio, pod…); el texto se recorre al buscar |
| Buscar texto libre o filtrar por campos del JSON | Inmediato, en cualquier campo | Posible, pero recorre los logs del periodo |
| Memoria | **Alta**: OpenSearch usa 1.6 GiB él solo; por eso tiene su propio nodo | Baja: pensado para guardar barato |
| Dónde se consulta | Dos interfaces: OpenSearch Dashboards (logs) y Jaeger UI (trazas) | Una: todo en Grafana |
| Logs y trazas en el mismo almacén | ✅ Los dos en OpenSearch: un solo componente que respaldar y vigilar | Loki y Tempo son dos almacenes distintos |
| Salto log ↔ traza | Por `trace_id`, con enlaces configurados por nosotros en los dos sentidos | Integrado en Grafana |

**Lo que ganamos:** búsquedas rápidas y flexibles sobre cualquier campo, un
solo almacén para logs y trazas, y la UI de Jaeger, especializada en trazas.
**Lo que nos costó:** un worker dedicado de 5 GB para OpenSearch, dos
interfaces en lugar de una y configurar a mano lo que en Grafana viene
integrado (index patterns, enlaces, retención). El documento del proyecto ya lo
advertía: los proyectos con OpenSearch o Elasticsearch debían planear nodos con
memoria suficiente desde la semana 1, y por eso el clúster tiene 4 nodos.

---

## 14. Cómo reproducir esta etapa

Con las etapas 1 a 7 listas:

1. **`git push`** de `apps/opensearch.yaml`, `apps/opensearch-dashboards.yaml`, `apps/fluent-bit.yaml`, `apps/logging.yaml` y la carpeta `logging/`. No hay Secrets que crear: OpenSearch corre sin plugin de seguridad.
2. Esperar unos **5–10 minutos**: OpenSearch tarda en arrancar. Mientras tanto Jaeger se reinicia hasta que OpenSearch responde, y la Application `logging` queda en *Syncing* mientras su Job espera.
3. Comprobar que `kubectl -n logging logs job/configurar-opensearch` termine con `Configuración lista.` y que el clúster esté en verde.
4. **Conectar los servicios:** `OTEL_EXPORTER_OTLP_ENDPOINT=http://jaeger.logging:4318` en los 4 `tienda/<servicio>/config.env` y `git push`.
5. Encender el generador de tráfico y hacer las pruebas de la sección 10.

---

## 15. Rubro de logs y trazas: qué queda cubierto

| Pide el proyecto | Estado |
|---|---|
| Fluent Bit → OpenSearch; Jaeger con almacenamiento en OpenSearch; OpenSearch Dashboards y Jaeger UI | ✅ Secciones 5 a 7 |
| Logs JSON en stdout con nivel, servicio y `trace_id` | ✅ Desde la etapa 5; llegan como campos (sección 6) |
| OpenTelemetry con FastAPI y el driver de la base, por OTLP; cambiar de backend solo cambia el endpoint | ✅ Sección 9 |
| Logs y trazas con almacenamiento persistente en PVC | ✅ OpenSearch en un PVC de 20 GiB |
| Una traza de un pedido muestra frontend → pedidos → BD con el tiempo de cada tramo | ✅ Sección 10.2 |
| Desde un log de error se llega a su traza por `trace_id` | ✅ Sección 10.3, con un clic |
| **Verificación:** filtrar logs ERROR de un servicio; traza de un pedido de punta a punta; ir de un log a su traza | ✅ Secciones 10.2 y 10.3 |
| Comparar el stack con el de otro equipo | ✅ Sección 13 |

---

## 16. Evidencias

Van en [`docs/evidencias/`](evidencias/):

- Jaeger: la traza `POST /pagar` con sus 17 tramos y las consultas a PostgreSQL.
- Discover filtrado por el `trace_id` del pedido: los 5 logs de la compra.
- Discover con "Errores de la tienda" y `nivel:ERROR and servicio:svc-eventos`.
- Jaeger: la traza del error con el tramo de svc-eventos en rojo y sus atributos (`error: true`, `http.status_code`).
- La página "¡Uy! Algo salió mal" con el folio de error.
- Argo CD con `opensearch`, `opensearch-dashboards`, `fluent-bit` y `logging` en Synced / Healthy.
- Jaeger con los servicios `pipelinerun-reconciler` y `taskrun-reconciler`, y la traza de un PipelineRun.
- `_cat/indices` con los índices en verde.
