#!/bin/sh

HEX=$(printf '%s' "$PWD" | xxd -p | tr -d '\n')
code --file-uri "vscode-remote://dev-container+$HEX/workspace/workspace.code-workspace"