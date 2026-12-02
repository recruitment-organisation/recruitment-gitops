#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
gitops_root="$(cd "${script_dir}/.." && pwd)"
environment_file="${gitops_root}/values/aws-smoke/environment.yaml"

public_ip="${1:-}"

if [[ -z "${public_ip}" ]]; then
  kubectl_args=()
  if [[ -n "${KUBE_CONTEXT:-}" ]]; then
    kubectl_args+=(--context "${KUBE_CONTEXT}")
  fi

  ingress_endpoint="$(kubectl "${kubectl_args[@]}" \
    --namespace ingress-nginx \
    get service ingress-nginx-controller \
    --output jsonpath='{.status.loadBalancer.ingress[0].hostname}')"

  if [[ -z "${ingress_endpoint}" ]]; then
    public_ip="$(kubectl "${kubectl_args[@]}" \
      --namespace ingress-nginx \
      get service ingress-nginx-controller \
      --output jsonpath='{.status.loadBalancer.ingress[0].ip}')"
  else
    public_ip="$(getent ahostsv4 "${ingress_endpoint}" | awk 'NR == 1 { print $1 }')"
  fi
fi

if [[ ! "${public_ip}" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid or unavailable public IPv4 address: ${public_ip:-<empty>}" >&2
  exit 1
fi

IFS=. read -r octet1 octet2 octet3 octet4 <<<"${public_ip}"
for octet in "${octet1}" "${octet2}" "${octet3}" "${octet4}"; do
  if (( octet < 0 || octet > 255 )); then
    echo "Invalid public IPv4 address: ${public_ip}" >&2
    exit 1
  fi
done

sslip_domain="${public_ip//./-}.sslip.io"
sed -Ei "s#^([[:space:]]*sslipDomain:).*#\1 ${sslip_domain}#" "${environment_file}"

echo "Updated ${environment_file}"
echo "AWS smoke public hosts now derive from ${sslip_domain}"
echo "Review and commit the GitOps diff; this script does not apply or sync the cluster."
