# Toola Focused Editor Design

## Goal

Make script editing the primary experience in Toola. The editor screen should be mostly code, while run results and permission management move to dedicated screens.

## Approach

Use Runestone as the iOS code editor and TreeSitterLanguages for JavaScript syntax highlighting. Keep JavaScript execution semantics unchanged, but add a separate syntax validation path that parses code without executing Toola bridges or user side effects.

## User Experience

- The script editor screen shows a large JavaScript editor and a compact toolbar.
- The toolbar exposes Run, Result, Permissions, and script details.
- Running state is visible without occupying form sections.
- Run results are shown in a dedicated result screen with status, duration, and logs.
- Permission declaration and current decisions are shown in a dedicated permission screen.
- Syntax errors are shown near the editor and do not execute the script.

## Components

- `CodeEditorView`: SwiftUI wrapper around Runestone with JavaScript highlighting.
- `SyntaxDiagnostic`: small core model for syntax check status.
- `ScriptRuntime.validateSyntax(_:)`: parses JavaScript in an isolated JSContext without running the script body.
- `EditorView`: focused screen that owns the draft and presents navigation to details, permissions, and result.
- `RunResultView`: reusable result detail screen used from the editor and console.
- `ScriptPermissionsView`: permissions declaration and decision screen.
- `ScriptMetadataView`: script name, description, tags, and favorite controls.

## Testing

- Core tests cover valid JavaScript, invalid JavaScript, and no side effects during syntax validation.
- UI tests verify the editor screen exposes a large editor, does not inline permission toggles or run logs, and can navigate to result and permission screens.
- Existing run/close and slow HTTP UI tests remain green after updating to the new result screen.

## Constraints

- iOS deployment target remains 16.0.
- Existing JS bridge API remains compatible.
- Syntax checking must not trigger `$http`, `$storage`, clipboard, or UI bridges.
- If Runestone cannot be resolved by SwiftPM, fall back to the current TextEditor wrapper behind the same `CodeEditorView` boundary while keeping the page split and syntax validation.
