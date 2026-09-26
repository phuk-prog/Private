# UK Bank Holiday Dataset

Money Calendar keeps UK bank-holiday behavior offline and deterministic.

## Dataset version

`govuk-bank-holidays-2019-2028-2026-09-26-v1`

Authoritative published-date horizon: **2019 through 2028**.

Source checked on 2026-09-26:
- https://www.gov.uk/bank-holidays
- https://www.gov.uk/bank-holidays.json

The GOV.UK Bank Holidays API is the authoritative source used to validate this embedded version.

## Model

Routine statutory holidays are generated from stable regional rules. A versioned offline exception dataset then changes or adds dates where an algorithm alone would be wrong.

The embedded exception set currently covers:
- 2020 Early May holiday moved to 8 May for VE Day,
- 2022 Spring holiday moved to 2 June,
- 3 June 2022 Platinum Jubilee bank holiday,
- 19 September 2022 State Funeral bank holiday,
- 8 May 2023 Coronation bank holiday,
- 15 June 2026 Scotland World Cup bank holiday.

Scotland's baseline deliberately includes **Good Friday but not Easter Monday**, matching GOV.UK. England/Wales and Northern Ireland retain Easter Monday.

Northern Ireland regional St Patrick's Day and Battle of the Boyne substitute-day rules remain part of the baseline. Scotland retains 2 January, first-Monday-in-August summer holiday and St Andrew's Day rules.

## Beyond the published horizon

For years after 2028, Money Calendar continues using the statutory baseline so long-range forecasts remain usable, but those years are not marked authoritative because future one-off holidays cannot be predicted.

When GOV.UK publishes later dates or announces a one-off holiday, update the exception dataset/version and regression tests before release.

## User overrides

Dates stored locally in `bank_holidays` are additive custom holidays. They are merged with the regional offline calendar and remain available without network access.

No network permission or runtime holiday API dependency is introduced.
