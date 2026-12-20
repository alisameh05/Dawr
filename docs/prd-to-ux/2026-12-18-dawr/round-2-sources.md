# Round 2 · Flutter interaction references

The [PRD](../../PRD.md) and [database contract](../../DATABASE.md) define the behavior. The Flutter APIs below suggest how to present it. Check each interaction with TalkBack, enlarged text, Arabic RTL and English LTR. When [MediaQuery.disableAnimationsOf](https://api.flutter.dev/flutter/widgets/MediaQuery/disableAnimationsOf.html) is true, show the new state immediately.

## C1 · People ahead

Use [AnimatedSwitcher](https://api.flutter.dev/flutter/widgets/AnimatedSwitcher-class.html) with a key for the latest count. Fade directly from 5 to 2 if three people leave together. Keep the Ticket number and controls still. Give TalkBack one localized phrase for the current count, excluding the outgoing text. At zero, show “Next up” until Staff calls the Ticket.

## C2 · Called countdown

Pair a determinate [CircularProgressIndicator](https://api.flutter.dev/flutter/material/CircularProgressIndicator-class.html) with steady minutes and seconds. Derive the remaining fraction from `calledAt` and `graceExpiresAt`, including after resume or Recall. Announce the call and desk instruction once. Make remaining time readable on focus without speaking every tick. Stop at zero and wait for the server’s Ticket status.

## C3 · Six-character Queue code

Use one labeled [TextField](https://api.flutter.dev/flutter/material/TextField-class.html) for typing, pasting and correcting the whole code. Keep the value LTR in both languages. Accept either case and explain invalid characters inline, including 0, O, 1, I and L. Preserve input and focus on error. A valid submission opens Queue preview before Join.

## C4 · Offline banner

Place a persistent, wrapping banner above the last synced content. Use a [live region](https://api.flutter.dev/flutter/semantics/SemanticsProperties/liveRegion.html) for connectivity changes and keep retry attempts silent. Pair the icon with localized status text. Disable mutations until fresh data arrives, then remove the banner and restore eligible actions without replaying taps.

## C5 · Staff waiting list

Use [AnimatedList](https://api.flutter.dev/flutter/widgets/AnimatedList-class.html) to insert and remove rows by Ticket identity in Queue order. Keep the active Ticket and one-tap action outside the scrolling list. Preserve focus on surviving rows. Read each row’s Ticket number and walk-in label where applicable. Exclude departing rows from focus and touch.

## C6 · Drain or cancel

Use a scrollable [modal bottom sheet](https://api.flutter.dev/flutter/material/showModalBottomSheet.html) with a localized title and dismissal label. Explain that Drain stops joins and finishes existing Tickets. Separate the destructive option, name the Waiting and Called Tickets it cancels, and require explicit confirmation. While Serving, explain why Staff must Complete first. Dismissal leaves the Queue unchanged and returns focus to Close Queue.

## C7 · One-time rating

Use [RadioGroup](https://api.flutter.dev/flutter/widgets/RadioGroup-class.html) for five mutually exclusive star choices. Label each value out of five and distinguish selection with filled and outlined stars. Let Customers revise the selection before a separate Submit action. Explain that the private review is final. After success, replace the form with a submitted status. Enforce the 24-hour window from completion.

## C8 · Admin hourly bars

Plot served Tickets by service start hour in Cairo time using DB-12 `hourlyCounts`. Keep filters visible. Expose each hour and count through [CustomPainter.semanticsBuilder](https://api.flutter.dev/flutter/rendering/CustomPainter/semanticsBuilder.html), including zero hours. Show the same detail on tap or focus, with a text list for enlarged type. Distinguish a successful empty result from a failed read.
