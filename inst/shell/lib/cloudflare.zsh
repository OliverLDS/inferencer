#!/usr/bin/env zsh

inferencer_cloudflare_setup() {
  inferencer_require_command curl
  inferencer_require_command jq
  inferencer_require_api_key "${CLOUDFLARE_AI_TOKEN:-}" "CLOUDFLARE_AI_TOKEN"
  inferencer_require_api_key "${CLOUDFLARE_ACCOUNT_ID:-}" "CLOUDFLARE_ACCOUNT_ID"
  CLOUDFLARE_BASE_URL="https://api.cloudflare.com/client/v4/accounts/${CLOUDFLARE_ACCOUNT_ID}/ai"
}

inferencer_cloudflare_catalog() {
  local page=1 response rows='[]' total size count
  while (( page <= 1000 )); do
    response="$(curl --silent --show-error --fail --max-time "${CLOUDFLARE_TIMEOUT:-120}" \
      -H "Authorization: Bearer $CLOUDFLARE_AI_TOKEN" \
      --get --data-urlencode "page=$page" --data-urlencode 'per_page=100' \
      "${CLOUDFLARE_MODELS_URL:-$CLOUDFLARE_BASE_URL/models/search}")" || return $?
    if ! printf '%s' "$response" | jq -e '.success == true and (.result | type == "array")' >/dev/null; then
      inferencer_print_error_response "$response"
      return 1
    fi
    rows="$(printf '%s\n%s\n' "$rows" "$response" | jq -cs '.[0] + .[1].result')"
    total="$(printf '%s' "$response" | jq -r '.result_info.total_count // -1')"
    size="$(printf '%s' "$response" | jq -r '.result_info.per_page // 100')"
    count="$(printf '%s' "$response" | jq '.result | length')"
    if (( (total >= 0 && page * size >= total) || (total < 0 && count < size) )); then
      printf '%s' "$rows" | jq --argjson pages "$page" --argjson total "$total" '
        unique_by(.id) | {success:true, result:., result_info:{count:length,pages_fetched:$pages,
          reported_total_count:(if $total < 0 then null else $total end)}}'
      return 0
    fi
    (( page += 1 ))
  done
  print -r -- "Error: Cloudflare catalog pagination exceeded 1000 pages." >&2
  return 1
}

inferencer_cloudflare_print_catalog() {
  if [[ "$INFERENCER_JSON" == true ]]; then
    jq .
  else
    jq -r '["name","task"], (.result[] | [.name, .task.name // ""]) | @tsv'
  fi
}
