#!/bin/bash
source "$(dirname "$0")/common.sh"
xcrun swiftc "${flags[@]}" "${core[@]}" Tests/Audit.swift -o .build/audit
.build/audit
