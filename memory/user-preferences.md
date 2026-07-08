# User Preferences — ישראלה

> Product agent updates when the user expresses preferences. Newest at top.

---

## Communication

- Prefer **Hebrew** for user-facing app copy and agent coordination docs.
- User wants **clear separation** of registration vs login — not mixed on one screen.

## Auth & account

- **Registration:** full name, email, phone → verify → ID/passport photo → operator approval → enter app.
- **Login:** email + phone → verify → enter app if approved; **no ID re-upload**.
- Operator (user) approves identity before users access map/SOS/friends.

## Scope control

- **Do not add features** or change structure/buttons without explicit user approval.
- **Do not commit/push/deploy** without explicit user request.
- Suggestions for new features: text only until approved.

## Technical preferences

- Primary Xcode project: **`Israela.xcodeproj`** (not legacy `ישראלה.xcodeproj`).
- GitHub repo: **`spivakadam1-netizen/SH-Group`**.
- Email OTP (6 digits) preferred over SMS while SMS/APNs unstable.

## Workflow preferences

- AI company model: Manager assigns → branch work → QA → code review → user merge approval.
- Documentation in repo (`agents/`, `brains/`, `memory/`, `tasks/`).

---

## Template

```markdown
## YYYY-MM-DD — <preference topic>
- User said:
- Implication for agents:
```
