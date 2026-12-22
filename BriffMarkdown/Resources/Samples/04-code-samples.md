# Code, with a little colour

Fenced code is syntax-highlighted, then framed with a language label and a copy button.

## Swift

```swift
struct Note: Identifiable, Codable {
    let id: UUID
    var title: String
    var body: String
    var isPinned: Bool
}

func pinnedNotes(_ notes: [Note]) -> [Note] {
    notes.filter(\.isPinned).sorted { $0.title < $1.title }
}
```

## TypeScript

```typescript
type Theme = "system" | "light" | "dark";

function nextTheme(current: Theme): Theme {
  const order: Theme[] = ["system", "light", "dark"];
  return order[(order.indexOf(current) + 1) % order.length];
}
```

## JSON

```json
{
  "title": "A small note",
  "theme": "system",
  "fontSize": 16,
  "tags": ["reading", "writing"]
}
```

## Shell

```bash
swift build
open "build/Briff Markdown.app"
```

## A plain block

```
No language was named for this block.
It stays readable and the copy button still works.
```
