#!/usr/bin/env bash
set -euo pipefail
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
cd "$ROOT"

npx --yes tree-sitter-cli generate grammar.js
for file in examples/complete.nflow test/fixtures/current-syntax.nflow \
  test/fixtures/latest-flow-syntax.nflow \
  test/fixtures/zed-highlight-regression.nflow test/fixtures/syntax-colors.nflow \
  test/fixtures/comment-colors.nflow \
  test/fixtures/template-render-input.nflow test/fixtures/template-render-contexts.nflow \
  test/fixtures/python-inline.nflow test/fixtures/embedded-languages.nflow \
  test/fixtures/editor-cross-regression.nflow; do
  output="$(npx --yes tree-sitter-cli parse --grammar-path . "$file" 2>&1)" || {
    printf '%s\n' "$output" >&2
    exit 1
  }
  if grep -Eq '\(ERROR|\(MISSING' <<<"$output"; then
    printf 'Tree-sitter parse failed for %s:\n%s\n' "$file" "$output" >&2
    exit 1
  fi
  if [[ "$file" == "test/fixtures/current-syntax.nflow" ]] && ! grep -Fq '(function_declaration ' <<<"$output"; then
    printf 'Tree-sitter did not recognize the latest @func declaration:\n%s\n' "$output" >&2
    exit 1
  fi
  if [[ "$file" == "test/fixtures/current-syntax.nflow" ]]; then
    for node in path_shorthand_field named_binding spread_field input_rooted_spread \
      function_call function_call_name argument_list if_block each_block; do
      grep -Fq "($node" <<<"$output" || {
        printf 'Tree-sitter did not recognize the Flow v0.95 syntax node %s:\n%s\n' "$node" "$output" >&2
        exit 1
      }
    done
  fi
  if [[ "$file" == "test/fixtures/zed-highlight-regression.nflow" ]]; then
    for node in function_call function_call_name local_binding binding_keyword; do
      grep -Fq "($node" <<<"$output" || {
        printf 'Tree-sitter did not recognize the Zed highlighting regression node %s:\n%s\n' "$node" "$output" >&2
        exit 1
      }
    done
  fi
  if [[ "$file" == "test/fixtures/syntax-colors.nflow" ]]; then
    for node in schema_declaration schema_field schema_tag_key pipeline_header pipeline_signature \
      pipeline_input pipeline_input_name pipeline_type pipeline_output pipeline_output_type \
      qualified_identifier modifier; do
      grep -Fq "($node" <<<"$output" || {
        printf 'Tree-sitter did not recognize syntax-color regression node %s:\n%s\n' "$node" "$output" >&2
        exit 1
      }
    done
  fi
  if [[ "$file" == "test/fixtures/latest-flow-syntax.nflow" ]]; then
    for node in include_directive include_path include_as_keyword include_alias directive_block directive_header_directive_name \
      directive_header_path directive_header_name directive_alias directive_alias_keyword directive_alias_name; do
      grep -Fq "($node" <<<"$output" || {
        printf 'Tree-sitter did not recognize latest Flow syntax node %s:\n%s\n' "$node" "$output" >&2
        exit 1
      }
    done
  fi
  if [[ "$file" == "test/fixtures/editor-cross-regression.nflow" ]]; then
    for node in include_directive include_path include_alias enum_declaration enum_member_name \
      macro_declaration macro_placeholder schema_declaration pipeline_header \
      function_declaration function_call function_call_name argument_list qualified_identifier; do
      grep -Fq "($node" <<<"$output" || {
        printf 'Tree-sitter did not recognize cross-editor regression node %s:\n%s\n' "$node" "$output" >&2
        exit 1
      }
    done
  fi
  printf 'Tree-sitter accepted %s\n' "$file"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  latest_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/latest-flow-syntax.nflow 2>&1)" || {
    printf 'Tree-sitter latest-syntax query failed for %s:\n%s\n' "$query" "$latest_output" >&2
    exit 1
  }
  for capture in 'text: `include`' 'text: `./modules/tool_module.nflow`' 'text: `AS`' \
    'text: `tools`' 'text: `require`' 'text: `./bundles/embed`' 'text: `candidate_review`' \
    'text: `llm`' 'text: `mercury3`' 'text: `on_error`' 'text: `when`' 'text: `else`' \
    ' - string,' ' - namespace,' ' - keyword.control,'; do
    grep -Fq "$capture" <<<"$latest_output" || {
      printf 'Expected latest Flow capture %s is missing from %s:\n%s\n' "$capture" "$query" "$latest_output" >&2
      exit 1
    }
  done
  printf 'Tree-sitter latest Flow directive, alias, and error-handler captures are correct in %s\n' "$query"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  color_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/syntax-colors.nflow 2>&1)" || {
    printf 'Tree-sitter syntax-color query failed for %s:\n%s\n' "$query" "$color_output" >&2
    exit 1
  }
  for capture in ' - property.builtin,' 'text: `xerr`' 'text: `on_error`' 'text: `input`' 'text: `result`' \
    ' - attribute,' 'text: `default`' 'text: `validation`' \
    'text: `pipeline`' ' - keyword.control,' 'text: `end`' 'text: `on_timeout`' \
    ' - function,' ' - punctuation.delimiter,' ' - variable.parameter,' 'text: `order_req`' \
    ' - type,' 'text: `TypedRequest`' 'text: `TypedResponse`' 'text: `retry`' 'text: `timeout`'; do
    grep -Fq "$capture" <<<"$color_output" || {
      printf 'Expected syntax-color capture %s is missing from %s:\n%s\n' "$capture" "$query" "$color_output" >&2
      exit 1
    }
  done
  pipeline_declaration_functions="$(grep -F ' - function,' <<<"$color_output" | grep -F 'text: `on_timeout`' | wc -l)"
  pipeline_reference_functions="$(grep -F ' - function,' <<<"$color_output" | grep -F 'text: `pipeline.on_timeout`' | wc -l)"
  if [[ "$pipeline_declaration_functions" -ne 1 || "$pipeline_reference_functions" -ne 1 ]]; then
    printf 'Expected separate pipeline declaration and qualified action function captures in %s:\n%s\n' \
      "$query" "$color_output" >&2
    exit 1
  fi
  printf 'Tree-sitter schema, pipeline, namespace, and modifier captures are correct in %s\n' "$query"
done

call_file="$(mktemp "${TMPDIR:-/tmp}/flow-call-XXXXXX.nflow")"
trap 'rm -f "$call_file"' EXIT
printf '%s\n' 'runtime.noop :timeout=1s :retry=1 ( value: "x" )' > "$call_file"
call_output="$(npx --yes tree-sitter-cli parse --grammar-path . "$call_file" 2>&1)" || {
  printf 'Tree-sitter rejected a v0.95 action call with repeated modifiers:\n%s\n' "$call_output" >&2
  exit 1
}
modifier_count="$(grep -c '(modifier ' <<<"$call_output" || true)"
if grep -Eq '\(ERROR|\(MISSING' <<<"$call_output" || \
   ! grep -Fq '(function_call ' <<<"$call_output" || \
   ! grep -Fq '(argument_list ' <<<"$call_output" || \
   [[ "$modifier_count" -ne 2 ]]; then
  printf 'Tree-sitter failed the repeated-modifier action-call regression:\n%s\n' "$call_output" >&2
  exit 1
fi
printf 'Tree-sitter accepted a v0.95 action call with two modifiers and parenthesized arguments\n'

for query in \
  zed/languages/flow/highlights.scm \
  zed-legacy-0.230.2/languages/flow/highlights.scm; do
  sample_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/template-render-input.nflow 2>&1)" || {
    printf 'Tree-sitter query failed for %s on the supplied sample:\n%s\n' "$query" "$sample_output" >&2
    exit 1
  }
  for capture in 'keyword.control' 'text: `range`' 'text: `end`' 'text: `.customer`' \
    'text: `.items`' 'text: `.`' 'punctuation.special'; do
    grep -Fq "$capture" <<<"$sample_output" || {
      printf 'Expected capture %s is missing from %s sample output:\n%s\n' "$capture" "$query" "$sample_output" >&2
      exit 1
    }
  done
  context_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/template-render-contexts.nflow 2>&1)" || {
    printf 'Tree-sitter query failed for %s on context fixture:\n%s\n' "$query" "$context_output" >&2
    exit 1
  }
  grep -Fq 'text: `.visible`' <<<"$context_output" || {
    printf 'The render template variable was not captured by %s:\n%s\n' "$query" "$context_output" >&2
    exit 1
  }
  if grep -Fq 'text: `.ignored`' <<<"$context_output"; then
    printf 'Ordinary or nested strings were incorrectly treated as Go templates by %s:\n%s\n' "$query" "$context_output" >&2
    exit 1
  fi
  printf 'Tree-sitter template captures are scoped correctly in %s\n' "$query"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  coalesce_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/current-syntax.nflow 2>&1)" || {
    printf 'Tree-sitter ?? query failed for %s:\n%s\n' "$query" "$coalesce_output" >&2
    exit 1
  }
  grep -Fq 'text: `??`' <<<"$coalesce_output" || {
    printf 'The ?? operator was not captured as one token by %s:\n%s\n' "$query" "$coalesce_output" >&2
    exit 1
  }
  printf 'Tree-sitter ?? operator capture is correct in %s\n' "$query"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  python_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/python-inline.nflow 2>&1)" || {
    printf 'Tree-sitter Python-injection query failed for %s:\n%s\n' "$query" "$python_output" >&2
    exit 1
  }
  grep -Fq 'injection.content' <<<"$python_output" || {
    printf 'Python injection content was not captured by %s:\n%s\n' "$query" "$python_output" >&2
    exit 1
  }
  grep -Eq 'capture: injection.content, start: \(2, 31\), end: \([0-9]+, 0\)' <<<"$python_output" || {
    printf 'Python injection did not capture only the block body in %s:\n%s\n' "$query" "$python_output" >&2
    exit 1
  }
  printf 'Tree-sitter Python injection is scoped correctly in %s\n' "$query"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  embedded_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/embedded-languages.nflow 2>&1)" || {
    printf 'Tree-sitter embedded-language query failed for %s:\n%s\n' "$query" "$embedded_output" >&2
    exit 1
  }
  injection_count="$(grep -c 'injection.content' <<<"$embedded_output" || true)"
  if (( injection_count < 11 )); then
    printf 'Expected 11 embedded-language body captures in %s, found %s:\n%s\n' "$query" "$injection_count" "$embedded_output" >&2
    exit 1
  fi
  printf 'Tree-sitter embedded-language injections are scoped correctly in %s\n' "$query"
done

for query in \
  zed/languages/flow/highlights.scm \
  zed/languages/flow/brackets.scm \
  zed-legacy-0.230.2/languages/flow/highlights.scm \
  zed-legacy-0.230.2/languages/flow/brackets.scm; do
  output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/current-syntax.nflow 2>&1)" || {
    printf 'Tree-sitter query failed for %s:\n%s\n' "$query" "$output" >&2
    exit 1
  }
  if grep -Eqi 'query error|unknown node type|invalid node type' <<<"$output"; then
    printf 'Tree-sitter query reported an error for %s:\n%s\n' "$query" "$output" >&2
    exit 1
  fi
  printf 'Tree-sitter query accepted %s\n' "$query"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  function_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/current-syntax.nflow 2>&1)" || {
    printf 'Tree-sitter @func query failed for %s:\n%s\n' "$query" "$function_output" >&2
    exit 1
  }
  for capture in 'text: `func`' 'text: `commerce.shippingFeeMinor`' 'variable.parameter' 'text: `string`'; do
    grep -Fq "$capture" <<<"$function_output" || {
      printf 'Expected @func capture %s is missing from %s:\n%s\n' "$capture" "$query" "$function_output" >&2
      exit 1
    }
  done
  printf 'Tree-sitter @func captures are scoped correctly in %s\n' "$query"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  current_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/current-syntax.nflow 2>&1)" || {
    printf 'Tree-sitter v0.95 syntax query failed for %s:\n%s\n' "$query" "$current_output" >&2
    exit 1
  }
  for capture in 'text: `as`' 'text: `...input.state`' 'text: `.customer.id`' \
    'text: `if`' 'text: `else`' 'text: `each`'; do
    grep -Fq "$capture" <<<"$current_output" || {
      printf 'Expected Flow v0.95 capture %s is missing from %s:\n%s\n' "$capture" "$query" "$current_output" >&2
      exit 1
    }
  done
  printf 'Tree-sitter Flow v0.95 syntax captures are correct in %s\n' "$query"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  comment_output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/comment-colors.nflow 2>&1)" || {
    printf 'Tree-sitter comment query failed for %s:\n%s\n' "$query" "$comment_output" >&2
    exit 1
  }
  for capture in 'comment' 'distribute.map' 'Slash comments remain supported'; do
    grep -Fq "$capture" <<<"$comment_output" || {
      printf 'Expected comment capture %s is missing from %s:\n%s\n' "$capture" "$query" "$comment_output" >&2
      exit 1
    }
  done
  grep -Fq ' - label,' <<<"$comment_output" && grep -Fq 'text: `fast`' <<<"$comment_output" || {
    printf 'Inline #fast selector was not kept as code in %s:\n%s\n' "$query" "$comment_output" >&2
    exit 1
  }
  comment_parse="$(npx --yes tree-sitter-cli parse --grammar-path . test/fixtures/comment-colors.nflow 2>&1)"
  hash_comment_count="$(grep -c '(hash_comment ' <<<"$comment_parse" || true)"
  if [[ "$hash_comment_count" -ne 2 ]] || grep -Eq '\(hash_comment \[4,' <<<"$comment_parse"; then
    printf 'Expected exactly the two whole-line hash comments and no inline selector comment in %s:\n%s\n' \
      "$query" "$comment_parse" >&2
    exit 1
  fi
  printf 'Tree-sitter hash and slash comment captures are correct in %s\n' "$query"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/zed-highlight-regression.nflow 2>&1)" || {
    printf 'Tree-sitter Zed regression query failed for %s:\n%s\n' "$query" "$output" >&2
    exit 1
  }
  for capture in 'keyword.control' 'text: `let`' 'variable' 'text: `tier`' \
    'function' 'text: `pricing.discountMinor`' 'property' 'text: `discount_minor`'; do
    grep -Fq "$capture" <<<"$output" || {
      printf 'Expected Zed regression capture %s is missing from %s:\n%s\n' "$capture" "$query" "$output" >&2
      exit 1
    }
  done
  if grep -E ' - function, .*text: `(tier|subtotal|let)`' <<<"$output"; then
    printf 'A variable or keyword was incorrectly highlighted as a function by %s:\n%s\n' "$query" "$output" >&2
    exit 1
  fi
  printf 'Zed variable, keyword, field, and function captures are correct in %s\n' "$query"
done

for query in zed/languages/flow/highlights.scm zed-legacy-0.230.2/languages/flow/highlights.scm; do
  output="$(npx --yes tree-sitter-cli query --grammar-path . "$query" test/fixtures/editor-cross-regression.nflow 2>&1)" || {
    printf 'Tree-sitter cross-editor regression query failed for %s:\n%s\n' "$query" "$output" >&2
    exit 1
  }
  call_count="$(grep -F ' - function,' <<<"$output" | grep -F 'text: `common.math.double`' | wc -l)"
  if [[ "$call_count" -ne 2 ]]; then
    printf 'Expected @func declaration and nested call to be functions in %s, found %s:\n%s\n' \
      "$query" "$call_count" "$output" >&2
    exit 1
  fi
  for capture in ' - function,' 'text: `common.pipeline.annotate`' \
    ' - variable.member,' 'text: `common.labels.source`' 'text: `request.name`' 'text: `Stage.queued`'; do
    grep -Fq "$capture" <<<"$output" || {
      printf 'Expected cross-editor capture %s is missing from %s:\n%s\n' "$capture" "$query" "$output" >&2
      exit 1
    }
  done
  if grep -E ' - function, .*text: `(common\.labels\.source|request\.name|Stage\.queued)`' <<<"$output" || \
     grep -E ' - variable\.member, .*text: `common\.pipeline\.annotate`' <<<"$output"; then
    printf 'A data path or pipeline action has the wrong function/member capture in %s:\n%s\n' "$query" "$output" >&2
    exit 1
  fi
  printf 'Zed function-call, pipeline-action, and data-member captures are correct in %s\n' "$query"
done
