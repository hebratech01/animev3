# Loxada Anime V3

Anime is the subscription-streaming department of Loxada V3. This repository contains its isolated application, database migrations, protected media workflows and integration boundary. It does not contain MangaLightNovel, Merchandise or Headquarters business data.

## Operational scope
- Administrator: supplier relationships, acquisition/negotiation, rights review, media inspection, canonical catalog, release, subscription-plan configuration, supplier compensation and support.
- Licensor and Production Contractor: scoped inquiries, quotations, binding-authority status, media delivery/correction and their own contractual/payment records.
- Subscriber: discovery, subscription and manual renewal, authorized playback, watchlist, viewing history, resume/restart and contextual support.

Anime does not manage production studios or internal contractor operations. Publication is gated independently by accepted media, exact version provenance, rights, readiness and authorized release. Playback additionally requires an eligible paid interval.

## Runtime and data boundary
- Next.js 16, React 19, Node 24, Supabase SSR and Supabase JS are pinned in package.json.
- Assigned Supabase project: apbffzvkvwgsttykjeea. Keep all Anime migrations and data in this project; do not connect to legacy projects or other department databases.
- The application verifies the current Supabase Auth user and active local Anime account. Authorization comes from database-side scoped commands and private schemas, not user-editable metadata.
- Supplier media is stored in a private bucket. Subscriber access is short-lived and checked against current rights, release, readiness and subscription state.
- Financial and rights operations use exact PHP minor-unit values, immutable accepted terms and durable replay protection. No subscription price or supplier terms are assumed.
- No service-role key belongs in the browser or repository.

## Cross-system authority
Anime uses the signed classroom exchange protocol with Headquarters for acquisition intent, grant/no-grant and terminal reconciliation. Exact Anime authority capabilities are enabled in both directions. The Anime outbound worker and HQ all-peer worker are scheduled and configured; actual signed HTTPS ping messages have completed successfully in both directions. These pings prove transport, not a commercial acquisition, budget authorization, grant or terminal business event. A real business round-trip still requires actual negotiated supplier terms, verified rights evidence and an HQ-approved budget.

## Development
- npm run dev — local development.
- npm run build — production build.
- npm run lint — lint.
- Database migrations are tracked under supabase/migrations.
- Rollback-only SQL regression suites are under database/tests. Their results must not be described as genuine browser, payment-provider, media-transfer or business-event acceptance.

## Current acceptance limits
Local transactional workflows and rollback regressions cover the main supplier-to-subscriber lifecycle. Remaining gates include a signed acquisition business round-trip, concurrent HQ exposure and terminal reconciliation, real media-byte/codec validation, actual provider financial outcomes, independent refund reviewer coverage, authenticated browser/device acceptance and end-to-end operational reconciliation. No bulk historical data population until core circulation is accepted.
