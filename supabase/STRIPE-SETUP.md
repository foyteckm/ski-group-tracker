# Club Groups: Stripe setup (one time)

Do it in Stripe **Test mode** first. When the test works, repeat steps 1, 2, 5 and 6 in Live mode.

## Stripe
1. Product catalog → Add product: **Club Groups Season Pass**, $20, one-time.
2. Payment Links → New → pick that product.
   - After payment: redirect to `https://foyteckm.github.io/ski-group-tracker/app/`
   - Create, then copy the link (`https://buy.stripe.com/...`).

## Supabase
3. SQL Editor → run:
   `grant select, update on public.accounts to service_role;`
4. Edge Functions → Deploy a new function → Via editor.
   - Name: `stripe-webhook`
   - Paste all of `supabase/functions/stripe-webhook/index.ts` from the repo → Deploy.
   - Open the function's settings → turn **Verify JWT** OFF → Save.

## Stripe
5. Developers → Webhooks → Add endpoint.
   - URL: `https://nchythluvlleitanwcis.supabase.co/functions/v1/stripe-webhook`
   - Event: `checkout.session.completed`
   - Copy the **Signing secret** (`whsec_...`).

## Supabase
6. Edge Functions → Secrets → add `STRIPE_WEBHOOK_SECRET` = the `whsec_...` value.

## Then
7. Send Claude the payment link from step 2. Claude puts it in the app.
8. Test: sign in with a test account, Settings → Get the Season Pass, pay with card `4242 4242 4242 4242`, any future date, any CVC. Reopen the app. Settings should say "Season Pass · active until Apr 30".

Never send Claude the Stripe secret key or the `whsec_` secret. They stay in Stripe and Supabase.
