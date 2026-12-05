# Society financial API

All endpoints are under `/api/v1/societies/:societyId`, require a bearer access
token and an active membership in that society, and return the standard
`{ "success": true, "data": { ... } }` envelope.

| Method and path | Access | Purpose |
| --- | --- | --- |
| `GET /flats` | Active member | Directory; residents receive only their assigned flat |
| `GET /flats/:flatId` | Active member | Flat detail with resident access constrained to their assigned flat |
| `PATCH /flats/:flatId/charges` | Secretary, Treasurer, Admin | Set or clear per-flat rate overrides |
| `GET /maintenance-config` | Active member | Read society billing rates |
| `PATCH /maintenance-config` | Secretary, Treasurer, Admin | Update one or more rate fields |
| `POST /bills/generate` | Treasurer, Admin | Generate bills for every flat in one cycle |
| `GET /bills` | Active member | Paginated bills; optional `status`, `flatId`, `page`, `limit` |
| `GET /bills/:billId` | Active member | Bill detail |
| `GET /payments` | Active member | Paginated payment history; optional `status`, `flatId`, `billId`, `page`, `limit` |
| `POST /bills/:billId/payments/offline` | Active member | Submit an offline payment for verification |
| `PATCH /payments/:paymentId/verification` | Treasurer | Approve or reject a pending offline payment |
| `GET /receipts` | Active member | Paginated receipts; optional `chargeType`, `flatId`, `page`, `limit` |
| `GET /receipts/:receiptId` | Active member | Receipt detail |
| `GET /dashboard` | Active member | Role-scoped financial summary |

Configuration fields are `maintenancePerSqFt`, `parkingPerSlot`,
`waterPerSqFt`, `sinkingFundPerSqFt`, `repairFundPerSqFt`, `otherPerFlat`, and
`dueDay` (integer from 1 through 28). Rates default to zero and `dueDay` defaults
to 10. Bill generation requires a positive maintenance rate and positive area
for every flat. The flat owner remains responsible when a flat is rented or
empty; bills are attached to the flat. Optional flat fields `maintenanceRateOverride` and
`parkingChargeOverride` override the society rates for that flat. The server
calculates amounts and records a snapshot on every issued bill; later rate
changes do not alter existing bills.

Set either flat override to a non-negative number, or send `null` to clear it:

```json
{ "maintenanceRateOverride": 3.25, "parkingChargeOverride": null }
```

Generate a cycle with:

```json
{ "billingMonth": 12, "billingYear": 2026 }
```

Submit an offline payment with `offlineMode` from `upi`, `bank_transfer`,
`cheque`, `dd`, `cash`, or `other`. A trimmed transaction reference is required
for all modes except cash. Amount, payer, bill state, and society are resolved
server-side; clients cannot complete online payments.

Approve with `{ "decision": "approve" }`, or reject with
`{ "decision": "reject", "rejectionReason": "..." }`. Approval marks the bill
paid and issues immutable `maintenance` and, when the bill has a parking
charge, `parking` receipts. The maintenance receipt covers the bill total
excluding parking. Rejected/pending payments do not mark a bill paid.
Treasurer and Secretary roles do not grant any member-management permissions.

Offline payment approval uses a MongoDB transaction so payment, bill, receipts,
and audit records commit together. The database must support transactions (a
replica set or `mongos` deployment).
