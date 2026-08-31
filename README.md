## Design

- Standard `Account` records represent lenders.
- `Loan__c` stores loan inputs and references the lender.
- `Loan_Balance__c` stores one balance per loan/reporting month.
- `Lender_Incentive_Config__c` stores independent registration, OI, and FLC eligibility plus rates.
- `Incentive_Multiplier__c` stores administrator-maintained country or value-chain multipliers.
- `Incentive__c.Loan_Key__c` is a unique external ID used for idempotent upsert.

The Apex responsibilities are intentionally small:

- `IncentiveCalculator` orchestrates bulk queries, registration, quarter-end grouping, and persistence.
- `IncentiveCalculationService` performs deterministic calculations without SOQL or DML.
- `LenderIncentiveConfigService` retrieves and validates configuration in bulk.
- `LenderIncentiveConfig` is the in-memory configuration value object.

## Eligibility and error policy

`Can_Register__c`, `OI_Eligible__c`, and `FLC_Eligible__c` are independent.

- Registration throws a clear exception when `Can_Register__c` is false.
- OI and FLC maxima/accrual are independently zero when the corresponding eligibility is false.
- Missing or duplicate active lender configuration is a hard error; no incentives are written.
- Duplicate multiplier keys, duplicate incentives, and duplicate monthly balances are hard errors.
- Missing multiplier configuration uses the neutral value `1.0`.
- Malformed bonus JSON is surfaced as a calculation error rather than silently reducing earnings.

## Calculation assumptions

- Percent fields are entered as displayed percentages and divided by 100 in Apex.
- OI qualifies when loan amount is greater than or equal to the configured OI minimum.
- Revenue-derived OI is `Revenue * OI Revenue Rate` when revenue meets its threshold.
- Existing fixed bonuses are preserved: youth-owned 1,000; climate-smart 2,000;
  gender-inclusive 1,500.
- OI impact is preserved as a configured currency amount per point.
- Country multiplier is applied to OI, followed by value-chain multiplier.
- FLC is `Loan Amount * (Base Rate + Returning Increment + Impact Rate Per Point * Points)`.
- Monthly OI accrual receives country and value-chain multipliers; FLC accrual does not, matching
  the source description that those adjustments belong to OI.
- A quarter must start on January 1, April 1, July 1, or October 1.
- `Quarterly_Earnings__c` stores the latest calculated quarter. Historical quarter records and
  effective-dated configuration are documented future enhancements.

## Example configuration preserving the starter values

| Field | Value |
|---|---:|
| Minimum OI Loan Amount | 15,000 |
| Minimum FLC Loan Amount | 0 |
| OI Revenue Threshold | 1,000,000 |
| OI Revenue Rate | 0.15% |
| OI Impact Amount Per Point | 0.005 |
| FLC Base Rate | 4% |
| FLC Returning Increment | 1% |
| FLC Impact Rate Per Point | 0.5% |
| OI Monthly Accrual Rate | 6% |
| FLC Monthly Accrual Rate | 5.5% |

Add country/value-chain multiplier records only where an adjustment exists. For example, add a
Country/`Kenya` record with `1.1` and a Value Chain/`Coffee` record with `1.2`.

## Deploy and test

Authenticate a Developer Edition, Trailhead Playground, or other org with custom-object capacity:

```powershell
sf org login web --alias aceli-dev --set-default
sf project deploy start --source-dir force-app --target-org aceli-dev --test-level RunLocalTests --wait 30
sf apex run test --target-org aceli-dev --test-level RunLocalTests --code-coverage --wait 30
```



## Tests included

- Exact OI and FLC values.
- Below/exact threshold behavior and null loan amount.
- Independent OI/FLC eligibility states.
- All fixed bonuses and malformed JSON.
- Country, value-chain, combined, and neutral multipliers.
- One- and three-month accrual.
- Quarter date scoping.
- Existing-record update and repeated-run idempotency.
- Missing/duplicate configuration errors.
- A 200-loan bulk transaction with fixed query/DML counts.