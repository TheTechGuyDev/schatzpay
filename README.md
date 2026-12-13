# SchatzPay

Payment gateway for SchatzWallet. Same Supabase backend as SchatzApp.

| Folder | Site | Test link |
|---|---|---|
| `checkout/` | checkout.schatzpay.com | https://thetechguydev.github.io/schatzpay/checkout/?p=demo |
| `dashboard/` | dashboard.schatzpay.com | https://thetechguydev.github.io/schatzpay/dashboard/ |
| `admin/` | later | |

Backend (in the SchatzApp repo): `docs/sql/043_schatzpay.sql` and the `schatzpay` edge function.

## Merchant API

Base URL: `https://hkcykdxiinvmepxebdsm.supabase.co/functions/v1/schatzpay`
Header: `Authorization: Bearer sk_live_...` (from the dashboard, never put it in a website or app)

**Create a payment**
```
POST /initialize
{ "amount": 12500, "reference": "ORDER-1001", "description": "Domain",
  "callback_url": "https://yourshop.com/paid", "customer_email": "a@b.com", "metadata": {} }
-> { "status": true, "data": { "checkout_url": "...", "code": "sp_...", "reference": "ORDER-1001" } }
```
Send the customer to `checkout_url`. After paying they return to `callback_url?reference=...&status=success`.

**Check a payment (always do this before giving value)**
```
GET /verify/ORDER-1001
-> { "status": true, "data": { "status": "success", "amount": 12500, "fee": 100, ... } }
```

**Refund**
```
POST /refund   { "reference": "ORDER-1001", "amount": 5000, "reason": "Out of stock" }
```
`amount` is optional (full refund). The SchatzPay fee is not returned.

**Webhooks** (`charge.success`, `refund.processed`)
Header `x-schatzpay-signature` = hex HMAC-SHA512 of the raw body, key = your webhook secret.

**Fees** (paid by the merchant): under ₦10,000 → ₦40; ₦10,000 and above → ₦100.
