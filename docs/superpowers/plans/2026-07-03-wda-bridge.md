# WDA Bridge Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a Toola `$wda` JavaScript API that controls an already-running WebDriverAgent app through HTTP while keeping each script run's facade state isolated.

**Architecture:** ToolaCore owns a small synchronous WDA client protocol and injects per-run bridge functions into `ScriptRuntime`. The JavaScript bootstrap exposes ergonomic helpers such as `$wda.start`, `$wda.open`, `$wda.close`, `$wda.tap`, `$wda.find`, `$wda.request`, and `$wda.stop`, while Swift handles permission checks and session-path construction.

**Tech Stack:** Swift, JavaScriptCore, URLSession-backed HTTP, XCTest.

## Global Constraints

- Do not embed or reimplement WebDriverAgent; treat it as an external HTTP service at `http://localhost:8100`.
- Add a dedicated `wda` permission instead of reusing `network`.
- Keep `$wda` state per script run; do not share JS facade/session variables across runs.
- Support a raw request escape hatch so WDA endpoints not covered by convenience helpers remain callable.
- Current WDA allows only one active session per runner, so this first pass isolates Toola objects but does not promise true concurrent WDA sessions.

---

### Task 1: Runtime API and Permission

**Files:**
- Modify: `Sources/ToolaCore/Models.swift`
- Modify: `Sources/ToolaCore/ScriptRuntime.swift`
- Test: `Tests/ToolaCoreTests/ScriptRuntimeTests.swift`

**Interfaces:**
- Produces: `Permission.wda`
- Produces: `ToolaWDAClient` with `request(method:path:body:) throws -> String`
- Produces: `$wda` JavaScript API in every script context

- [ ] **Step 1: Write failing tests**
  Add tests proving `$wda.start`, `$wda.open`, `$wda.close`, `$wda.tap`, `$wda.find`, element wrappers, raw requests, and permission denial.

- [ ] **Step 2: Verify tests fail**
  Run: `swift test --filter ScriptRuntimeTests`
  Expected: failure because `Permission.wda`, `ToolaWDAClient`, and `$wda` do not exist.

- [ ] **Step 3: Implement minimal Swift bridge**
  Add the permission, client protocol, default URLSession client, environment field, Swift bridge blocks, and JS bootstrap helpers.

- [ ] **Step 4: Verify tests pass**
  Run: `swift test --filter ScriptRuntimeTests`
  Expected: pass.

### Task 2: Template and Guide

**Files:**
- Modify: `Sources/ToolaCore/ScriptStore.swift`
- Modify: `Toola/ToolaJavaScriptGuide.html`
- Test: `Tests/ToolaCoreTests/ScriptStoreTests.swift`

**Interfaces:**
- Produces: `ScriptTemplates.wdaDemo`

- [ ] **Step 1: Write/update template tests**
  Assert the templates include a WDA demo with `$wda.start`, `$wda.tap`, `$wda.find`, and `wda` permission.

- [ ] **Step 2: Verify tests fail**
  Run: `swift test --filter ScriptStoreTests`
  Expected: failure because no WDA demo exists.

- [ ] **Step 3: Add demo and guide copy**
  Add a concise WDA demo that assumes WDA Runner is already running locally.

- [ ] **Step 4: Verify tests pass**
  Run: `swift test --filter ScriptStoreTests`
  Expected: pass.

### Task 3: Full Verification

**Files:**
- No new files.

- [ ] **Step 1: Run core tests**
  Run: `swift test`
  Expected: pass.

- [ ] **Step 2: Run app tests if available**
  Run the existing simulator `xcodebuild test` command only if simulator defaults are available in this environment.
