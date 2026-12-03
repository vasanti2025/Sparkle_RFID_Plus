# mob_invoice

Server should return this page the same way it returns `mob_quotation` and `mob_delivery_chalan`.

The file to load into permissions is `assets/invoice/invoice_entry_new.json`.

## Request

`POST /api/RoleManagement/GetAllUserPermissions-Optimized`

```json
{
  "ClientCode": "<client>",
  "UserId": 0,
  "isMobView": true,
  "PageName": "mob_invoice"
}
```

`PageName` must stay `mob_invoice`. Page id on the web control set is 127.

## What the app does

1. It asks the server for `mob_invoice`.
2. If the server has no controls yet, the app uses the JSON in this repo.
3. When the server response arrives, that response replaces the bundled layout. No app release is needed to show, hide, rename, reorder, or lock a field.

## What the server can change

| JSON field | Effect |
| --- | --- |
| `label`, `placeholder` | Text on the screen |
| `priority` | Order inside the same `place` |
| `visibility` | `ReadWrite`, `ReadOnly`, or `Hidden` |
| `type` | `input`, `inputselect`, `dropdown`, `date`, `number`, `checkbox`, `button` |
| `place` | Which part of the screen |

Required fields and dropdown values are fixed in the app. The JSON does not send `mandatory` or `options`.

## Places

| place | Screen |
| --- | --- |
| `top` | Invoice header |
| `lookup` | Scan, manual item, URD |
| `list` | Item cards |
| `item` | Add / edit item |
| `paymentsummary` | Discount, courier, and the sticky totals |
| `payment` | Payment sheet |
| `balancesettle` | Shown only when the balance is negative |
| `deal` | Offer and coupon |
| `button` | Save |
| `invoicelist` | Invoice list cards, search, create, edit, and delete |

## Keys are the logic

Do not rename `key`. The calculation, the save payload, and the validations read these keys. `Hidden` removes the field from the screen. The amount is still calculated. `ReadOnly` shows the calculated value and does not accept typing.

Payment mode `URD Adjust` is sent to the API as `UsedUrd`. Payment modes are fixed in the app: Cash, Card, UPI, RTGS, Cheque, Metal, Cash to Metal, Metal to Cash, Advance Used, URD Adjust, Credit Note Used, Loyalty Points, and Gold Scheme. Metal modes stay hidden while GST is on.
