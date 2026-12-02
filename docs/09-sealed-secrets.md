# Etapa 9 · Sealed Secrets

Proyecto 3 · Boletera de conciertos · DevOps 2026
Rol: Plataforma / CD · 1 de diciembre de 2026

Hasta la etapa 8, los 7 Secrets del proyecto (contraseñas de PostgreSQL y de
Grafana, token del bot de Telegram y las 3 credenciales de CI) se creaban a
mano con `kubectl create secret` y no estaban en Git. Funcionaba, pero era lo
único de la plataforma que **no** se podía reconstruir desde los repositorios.

Con **Sealed Secrets** cada Secret se guarda en Git **cifrado**, como un
objeto `SealedSecret`, y Argo CD lo aplica como todo lo demás. Solo el
controlador del clúster tiene la llave para descifrarlo y crear el Secret
real. Es uno de los **puntos extra** del proyecto.

---

## Índice

1. [Resultado](#1-resultado)
2. [Versiones y compatibilidad](#2-versiones-y-compatibilidad)
3. [Cómo funciona](#3-cómo-funciona)
4. [Archivos de esta etapa](#4-archivos-de-esta-etapa)
5. [Pasos y decisiones](#5-pasos-y-decisiones)
6. [Cambiar un valor o agregar un Secret](#6-cambiar-un-valor-o-agregar-un-secret)
7. [Verificación](#7-verificación)
8. [Cómo reproducir esta etapa](#8-cómo-reproducir-esta-etapa)
9. [Rubros cubiertos](#9-rubros-cubiertos)
10. [Evidencias y cómo mostrarlo](#10-evidencias-y-cómo-mostrarlo)

---

## 1. Resultado

```
$ kubectl -n argocd get app sealed-secrets
NAME             SYNC STATUS   HEALTH STATUS
sealed-secrets   Synced        Healthy

$ kubectl -n kube-system get pods -l app.kubernetes.io/name=sealed-secrets -o wide
sealed-secrets-controller-7978b88db6-lvrg6   1/1   Running   0   k8s-w3

$ kubectl get sealedsecrets -A
NAMESPACE    NAME             STATUS   SYNCED
ci           dockerhub                 True
ci           github-gitops             True
ci           github-webhook            True
monitoring   grafana-admin             True
monitoring   telegram-bot              True
tienda       postgres-admin            True
tienda       postgres-app              True
```

| Qué | Resultado |
|---|---|
| Controlador | ✅ v0.41.2 en k8s-w3, instalado por Argo CD (Application número 24) |
| Los 7 Secrets en Git | ✅ Como SealedSecret, con `encryptedData` y sin ningún valor legible |
| Adopción | ✅ Cada Secret tiene a su SealedSecret como dueño (`ownerReferences`); ninguno se borró ni se recreó |
| Sin interrupciones | ✅ Ningún pod se reinició. Grafana acepta la misma contraseña (HTTP 200) y el webhook de CI siguió funcionando |
| Llave privada | ✅ Respaldada fuera de Git (sección 5.5) |

---

## 2. Versiones y compatibilidad

| Componente | Versión | Por qué esa |
|---|---|---|
| Chart `sealed-secrets` | **2.22.0** (26 oct 2026) | La más reciente. El proyecto se movió de `bitnami-labs` a `bitnami`: el repositorio de Helm ahora es `https://bitnami.github.io/sealed-secrets` |
| Controlador | **v0.41.2** (imagen `docker.io/bitnami/sealed-secrets-controller:0.41.2`) | Compilado con `client-go` 0.37, la misma versión que el clúster (1.37.2). El chart pide Kubernetes ≥ 1.16 |
| `kubeseal` (cliente, en k8s-cp) | **0.41.2** | Debe ser de la misma versión que el controlador. Se verificó con el `sha256` publicado en el release |

La v0.41.0 trajo dos cambios útiles aquí:

- Si alguien modifica a mano un Secret que viene de un SealedSecret, el
  controlador lo **regresa a su valor** (el mismo *self-heal* que hace Argo CD
  con los demás objetos).
- Detecta llaves nuevas sin reiniciarse, lo que simplifica restaurar el
  respaldo (sección 8).

---

## 3. Cómo funciona

```mermaid
flowchart LR
    secret["Secret existente<br/>en el clúster"] -- "kubectl get → kubeseal<br/>(llave pública)" --> archivo["*-sealedsecret.yaml<br/>cifrado"]
    archivo -- "git push" --> git["GitHub"]
    git --> argocd["Argo CD"]
    argocd -- "aplica el SealedSecret" --> ctrl["Controlador<br/>(llave privada)"]
    ctrl -- "descifra y crea<br/>o actualiza" --> real["Secret real<br/>solo en el clúster"]
    real --> pods["Pods que lo usan"]
```

- **Cifrar** se hace con la **llave pública** del controlador: cualquiera con
  acceso al clúster puede cifrar.
- **Descifrar** solo se puede con la **llave privada**, que vive en un Secret
  de `kube-system` y nunca sale del clúster (salvo el respaldo).
- Cada valor queda ligado a **su nombre y su namespace** (modo `strict`, el de
  por defecto). Si alguien copia el archivo a otro namespace o a otro clúster,
  no se puede descifrar.

### ¿No contradice "ningún secreto en Git"?

No. Lo que el proyecto prohíbe es un **Secret real** en Git: un `Secret` de
Kubernetes solo tiene sus valores en base64, que cualquiera revierte con
`base64 -d`. En Git ahora hay objetos de otro tipo (`SealedSecret`) con el
valor cifrado, que solo el clúster puede abrir; el Secret real sigue
existiendo únicamente en el clúster. Por eso el mismo documento del proyecto
pone Sealed Secrets como punto extra.

Lo que **sí** rompería la regla es subir la llave privada, por eso su respaldo
se guarda fuera de los repositorios (sección 5.5).

---

## 4. Archivos de esta etapa

| Archivo | Qué hace |
|---|---|
| [`apps/sealed-secrets.yaml`](../apps/sealed-secrets.yaml) | Application: chart `sealed-secrets` 2.22.0 + `plataforma/sealed-secrets/values.yaml`, en `kube-system` |
| [`plataforma/sealed-secrets/values.yaml`](../plataforma/sealed-secrets/values.yaml) | Nombre, nodo, recursos y permisos del controlador (sección 5.1) |
| [`plataforma/sealed-secrets/sellar.sh`](../plataforma/sealed-secrets/sellar.sh) | Cifra un Secret que ya existe, sin que su valor salga en pantalla |
| [`plataforma/sealed-secrets/README.md`](../plataforma/sealed-secrets/README.md) | Resumen y comandos de uso diario |
| [`tienda/postgres/postgres-admin-sealedsecret.yaml`](../tienda/postgres/postgres-admin-sealedsecret.yaml) | Contraseña del administrador de PostgreSQL |
| [`tienda/postgres/postgres-app-sealedsecret.yaml`](../tienda/postgres/postgres-app-sealedsecret.yaml) | Contraseña de `boletera_app` (PostgreSQL y los 3 servicios) |
| [`monitoring/secretos/grafana-admin-sealedsecret.yaml`](../monitoring/secretos/grafana-admin-sealedsecret.yaml) | Usuario y contraseña de Grafana |
| [`monitoring/secretos/telegram-bot-sealedsecret.yaml`](../monitoring/secretos/telegram-bot-sealedsecret.yaml) | Token del bot de Telegram |
| [`equipoEmpiroso-app/tekton/dockerhub-sealedsecret.yaml`](https://github.com/obeedt/equipoEmpiroso-app/blob/main/tekton/dockerhub-sealedsecret.yaml) | Credenciales de Docker Hub (tipo `kubernetes.io/dockerconfigjson`) |
| [`equipoEmpiroso-app/tekton/github-gitops-sealedsecret.yaml`](https://github.com/obeedt/equipoEmpiroso-app/blob/main/tekton/github-gitops-sealedsecret.yaml) | Token de GitHub con el que Tekton escribe en el repo GitOps |
| [`equipoEmpiroso-app/tekton/github-webhook-sealedsecret.yaml`](https://github.com/obeedt/equipoEmpiroso-app/blob/main/tekton/github-webhook-sealedsecret.yaml) | Secreto con el que se verifica la firma del webhook |

Además, `tienda/postgres/kustomization.yaml` y `monitoring/kustomization.yaml`
incluyen sus archivos cifrados. En el repo app no hace falta: la Application
`ci` aplica todos los `.yaml` de `tekton/`.

---

## 5. Pasos y decisiones

Se hizo en dos commits, para que el controlador estuviera listo antes de que
llegara cualquier SealedSecret.

### 5.1 El controlador (commit 1)

| Decisión | Para qué |
|---|---|
| En `kube-system` con `fullnameOverride: sealed-secrets-controller` | Es donde y como `kubeseal` busca el controlador por defecto: los comandos no necesitan `--controller-name` ni `--controller-namespace` |
| `nodeSelector` del rol `metricas` (k8s-w3) | Es el worker con más memoria libre (2.3 GiB). Pide 10m de CPU y 32 MiB, con límite de 128 MiB |
| `rbac.serviceProxier.bind: false` | Por defecto el chart deja que **cualquier usuario autenticado** hable con el controlador por el proxy del API server. Solo lo usa `kubeseal` desde k8s-cp con el usuario admin, que ya tiene ese permiso |
| Renovación de llave cada 30 días (valor por defecto) | El controlador genera una llave nueva cada mes y **conserva las anteriores**: lo ya cifrado se sigue pudiendo abrir |

Antes de subirlo se probó con `helm template` + `kubectl apply --dry-run=server`.

### 5.2 Adoptar los Secrets que ya existían

El controlador no sobrescribe un Secret que no creó él. Para que tome control
de los 7 sin borrarlos se les puso una anotación:

```bash
kubectl -n tienda     annotate secret postgres-admin postgres-app            sealedsecrets.bitnami.com/managed=true
kubectl -n monitoring annotate secret grafana-admin telegram-bot             sealedsecrets.bitnami.com/managed=true
kubectl -n ci         annotate secret dockerhub github-gitops github-webhook sealedsecrets.bitnami.com/managed=true
```

Así no hubo un momento sin Secret: el controlador solo agrega su
`ownerReference` y escribe los mismos valores que ya tenían.

### 5.3 Cifrar sin ver los valores

Los SealedSecrets se generaron **a partir de los Secrets que ya estaban en el
clúster**, no volviendo a escribir tokens ni contraseñas. `sellar.sh` hace:

```bash
kubectl -n "$ns" get secret "$nombre" -o json \
  | jq '{apiVersion, kind, type, data,
         metadata: {name: .metadata.name, namespace: .metadata.namespace}}' \
  | kubeseal --format yaml > "$nombre-sealedsecret.yaml"
```

| Decisión | Para qué |
|---|---|
| De `kubectl` a `kubeseal` por tubería | El valor nunca se muestra ni queda en el historial de la terminal; solo se escribe ya cifrado |
| `jq` deja solo nombre, namespace, tipo y datos | Sin `uid`, `resourceVersion`, fechas ni la anotación `managed`, que no deben ir en Git |
| Mismos valores que antes | PostgreSQL guarda sus contraseñas al inicializarse: una contraseña nueva ya no coincidiría. Tampoco hubo que cambiar el token de Telegram ni los de CI |

Antes del push se comprobó cada archivo con `kubeseal --validate`: el
controlador confirmó que puede descifrar los 7.

### 5.4 Dónde vive cada archivo

Cada SealedSecret está **junto a lo que lo usa**, no en una carpeta aparte:

- Las contraseñas de PostgreSQL, en `tienda/postgres/` (Application `postgres`).
- Las de monitoreo, en `monitoring/secretos/` (Application `monitoring`).
- Las de CI, en `equipoEmpiroso-app/tekton/` (Application `ci`), junto al pipeline.

Así cada Application se despliega completa y en orden: por ejemplo, la
Application `ci` crea su namespace y sus Secrets en la misma sincronización.

El nombre `*-sealedsecret.yaml` no es casual: el `.gitignore` de los dos
repos bloquea `*secret*.yaml` (para que nunca se suba un Secret real por
error) y solo deja pasar `*sealed*secret*.yaml`.

### 5.5 La llave privada y su respaldo

Si el clúster se pierde o el controlador se reinstala sin su llave, los
archivos cifrados ya no se pueden abrir. Por eso se respaldó una vez:

```bash
kubectl -n kube-system get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml > ~/llave-sealed-secrets.yaml
```

El archivo se copió a la laptop **fuera de la carpeta de los repositorios**,
se guardó en un segundo lugar seguro y se borró de k8s-cp con `shred -u`.

Como el controlador genera una llave nueva cada 30 días, el respaldo se
repite cuando se cifre algo nuevo después de una renovación (los archivos
cifrados con la llave nueva solo se abren con ella).

---

## 6. Cambiar un valor o agregar un Secret

Ya no se usa `kubectl create secret` directamente en el clúster. Se genera el
Secret **en local** (`--dry-run=client`), se cifra y se sube. Ejemplo con un
token nuevo de Telegram, en k8s-cp, desde la raíz del repo GitOps:

```bash
read -rsp "Token nuevo del bot: " T; echo
kubectl -n monitoring create secret generic telegram-bot --from-literal=token="$T" \
  --dry-run=client -o json | kubeseal --format yaml > monitoring/secretos/telegram-bot-sealedsecret.yaml
unset T
git add monitoring/secretos/telegram-bot-sealedsecret.yaml && git commit -m "Rotar token del bot" && git push
```

Argo CD aplica el SealedSecret y el controlador actualiza el Secret. Los pods
que leen el valor como variable de entorno lo toman al reiniciarse.

Para un Secret que ya existe en el clúster basta con
`bash plataforma/sealed-secrets/sellar.sh <namespace> <secret> <carpeta>`.

---

## 7. Verificación

| Prueba | Comando | Resultado |
|---|---|---|
| Controlador | `kubectl -n kube-system get pods -l app.kubernetes.io/name=sealed-secrets` | `1/1 Running` en k8s-w3 |
| Los 7 se descifraron | `kubectl get sealedsecrets -A` | Los 7 con `SYNCED True` |
| Adopción | `kubectl -n monitoring get secret telegram-bot -o jsonpath='{.metadata.ownerReferences[0].kind}'` | `SealedSecret` (igual en los 7) |
| Argo CD | `kubectl -n argocd get app sealed-secrets postgres monitoring ci` | Las 4 en Synced / Healthy |
| Sin reinicios | `kubectl -n tienda get pods` | Los mismos pods y reinicios que antes del cambio |
| Grafana con su Secret | Pod temporal con `curl -u` usando `grafana-admin` contra `/api/user` | **HTTP 200** |
| CI con sus Secrets | El push al repo app disparó el PipelineRun `boletera-ci-lj5fq` | `Completed`. Como solo cambió `tekton/`, las pruebas y construcciones se omitieron |
| En Git no hay valores | Abrir cualquier `*-sealedsecret.yaml` en GitHub | Solo `encryptedData` con texto `AgB…` |

---

## 8. Cómo reproducir esta etapa

**Con el respaldo de la llave** (clúster nuevo o controlador reinstalado):

1. Restaurar la llave **antes** de que lleguen los SealedSecrets, o en
   cualquier momento después:
   ```bash
   kubectl apply -f llave-sealed-secrets.yaml
   kubectl -n kube-system delete pod -l app.kubernetes.io/name=sealed-secrets
   ```
2. Argo CD aplica todo y el controlador descifra los 7 Secrets. **No hay que
   crear ningún Secret a mano.**

**Sin el respaldo** (o con otra cuenta de Docker Hub, GitHub o Telegram):

1. Crear los 7 Secrets a mano con los comandos de
   [`tienda/README.md`](../tienda/README.md),
   [`monitoring/README.md`](../monitoring/README.md) y
   [`equipoEmpiroso-app/tekton/README.md`](https://github.com/obeedt/equipoEmpiroso-app/blob/main/tekton/README.md).
2. Instalar `kubeseal` en k8s-cp (sección 2), cifrarlos con `sellar.sh` y
   reemplazar los 7 archivos de los repos.
3. Respaldar la llave nueva (sección 5.5).

---

## 9. Rubros cubiertos

| Pide el proyecto | Estado |
|---|---|
| Ningún Secret real en Git; credenciales en Secrets | ✅ Se sigue cumpliendo: en Git solo hay SealedSecrets cifrados y los Secrets reales viven solo en el clúster |
| **Punto extra: Sealed Secrets** | ✅ Los 7 Secrets del proyecto, instalados y aplicados por Argo CD |
| README reproducible | ✅ Reproducir ya no depende de crear Secrets a mano si se tiene la llave |

---

## 10. Evidencias y cómo mostrarlo

Van en [`docs/evidencias/`](evidencias/):

- Argo CD con `sealed-secrets` en Synced / Healthy.
- Un `*-sealedsecret.yaml` abierto en GitHub (solo texto cifrado).
- `kubectl get sealedsecrets -A` con los 7 en `SYNCED True`.

Para la presentación, en menos de un minuto:

1. Abrir en GitHub `monitoring/secretos/telegram-bot-sealedsecret.yaml`:
   "esto es el token del bot, y nadie lo puede leer".
2. `kubectl get sealedsecrets -A` y `kubectl -n monitoring get secret telegram-bot`:
   "el controlador lo descifra dentro del clúster".
3. Si preguntan "¿y si se pierde el clúster?": la llave está respaldada fuera
   de Git y se restaura con un `kubectl apply` (sección 8).
