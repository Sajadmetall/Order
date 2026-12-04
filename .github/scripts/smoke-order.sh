#!/usr/bin/env bash
set -euo pipefail

api=${1%/}
customer=$2
deployment=${3:-local}

for attempt in {1..50}; do
  if response=$(curl --fail --silent --max-time 8 "$api/health/ready") &&
    jq -e --arg deployment "$deployment" '.status == "Healthy" and .deployment == $deployment' <<< "$response" > /dev/null; then
    break
  fi
  if [[ "$attempt" == 50 ]]; then
    printf 'Deployment %s did not become ready at %s.\n' "$deployment" "$api" >&2
    exit 1
  fi
  sleep 4
done

response=$(mktemp)
trap 'rm -f "$response"' EXIT
payload=$(jq -nc --arg customer "$customer" '{
  customerName: $customer,
  items: [{productName: "Notebook", quantity: 2, unitPriceAmount: 6.50, unitPriceCurrency: "EUR"}]
}')
status=$(curl --fail-with-body --silent --show-error --max-time 20 \
  --output "$response" --write-out '%{http_code}' --json "$payload" "$api/api/Order")
test "$status" = 201
order_id=$(jq -er 'strings | select(test("^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$"))' "$response")

curl --fail --silent --show-error --max-time 20 "$api/api/Order/$order_id" |
  jq -e --arg id "$order_id" --arg customer "$customer" '
    .id == $id and
    .customerName == $customer and
    .currency == "EUR" and
    .totalAmount == 13 and
    (.items | length == 1 and .[0].productName == "Notebook" and .[0].quantity == 2)
  ' > /dev/null
