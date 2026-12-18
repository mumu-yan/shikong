#!/bin/bash
source "$(dirname "$0")/common.sh"
xcrun swiftc "${flags[@]}" -Onone "${core[@]}" Sources/{Controller,Style,Home,Threads,Cleanup,Modals}.swift Tests/Render.swift -o .build/render
.build/render
