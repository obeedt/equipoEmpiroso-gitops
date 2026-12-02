#!/usr/bin/env bash
# Cifra un Secret que YA existe en el clúster y escribe su SealedSecret.
# Se corre en k8s-cp (necesita kubectl y kubeseal). El valor nunca sale en
# pantalla: va de kubectl a kubeseal por la tubería y solo se escribe cifrado.
#
#   bash sellar.sh <namespace> <secret> [carpeta-de-salida]
#   bash sellar.sh tienda postgres-app ~/sellados
#     → ~/sellados/postgres-app-sealedsecret.yaml
#
# Del Secret original solo se copian nombre, namespace, tipo y datos: nada de
# uid, resourceVersion ni fechas, que cambian en cada clúster.
set -euo pipefail

ns="${1:?namespace}"
nombre="${2:?nombre del Secret}"
salida="${3:-.}"
mkdir -p "$salida"

kubectl -n "$ns" get secret "$nombre" -o json \
  | jq '{apiVersion, kind, type, data,
         metadata: {name: .metadata.name, namespace: .metadata.namespace}}' \
  | kubeseal --format yaml > "$salida/$nombre-sealedsecret.yaml"

echo "Listo: $salida/$nombre-sealedsecret.yaml"
