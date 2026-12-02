# Initial password invitation expiry

Status: **IN PROGRESS**.

## Current state

Both administrator account-creation paths in `app/controllers/admin/profiles_controller.rb` send regular Devise reset instructions. `config/initializers/devise.rb` gives those links six hours from generation.

## Decision

Confirmed: new first-password invitations should last 48 hours; ordinary password resets should remain at six hours.

## Proposal

Keep Devise's existing token generation, password form, and single-use behavior. Persist the purpose of the current token on the user record, setting it when issuing the token: both admin invitation paths mark it as an invitation, and every normal reset replaces it with a normal reset token and purpose. Check the purpose on the same record as the token before applying the longer window. Existing tokens retain the six-hour default; no backfill or automatic resend.

Alternatives: a global 48-hour setting would also extend ordinary resets; inferring purpose from login history would also extend resets requested by users who have never signed in. Neither meets the agreed requirement.

## Checklist

- [x] Add a reversible migration for a nullable token-purpose marker (no marker means ordinary reset). **[ASK: migration — approved]** Verified migration, rollback, and reapplication in Docker; migration RuboCop and focused user spec passed.
- [x] Wire invitation issuance and expiry in both admin paths. Regression tests cover the 6-hour and 48-hour boundaries, replacement by a normal reset, and single-use behavior. Seven focused Docker examples passed. RuboCop is not green: it reports existing model/controller offenses and block-length offenses in the expanded spec.
