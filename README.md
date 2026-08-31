# Aceli Africa lender incentive configuration

## Assessment questions and answers

### How would you modify or extend `IncentiveCalculator` to support lender-level exceptions?

The implementation replaces lender-specific hardcoding with an Account-based configuration layer.
Each `Loan__c` references a lender through `Lender__c`, and each lender must have exactly one active
`Lender_Incentive_Config__c`. `LenderIncentiveConfigService` bulk-loads that configuration and its
optional multiplier records, validates it, and converts it into an in-memory
`LenderIncentiveConfig`. `IncentiveCalculationService` contains the deterministic OI, FLC, and
accrual formulas. `IncentiveCalculator` remains the bulk-safe orchestration and persistence layer.

This design makes an administrator's configuration change apply automatically the next time a loan
registration or quarterly calculation runs. No Apex deployment is needed to change lender
eligibility, thresholds, rates, or multipliers.

### 1. Changes to the incentive calculation logic

Eligibility is enforced before any amount is calculated:

- `Can_Register__c = false` stops loan registration with a clear exception and writes no incentive.
- `OI_Eligible__c = false` makes both maximum OI and OI accrual zero without affecting FLC.
- `FLC_Eligible__c = false` makes both maximum FLC and FLC accrual zero without affecting OI.
- A loan must meet the corresponding configured minimum using an inclusive `>=` comparison.
- Missing loan amounts cannot meet either threshold and therefore produce zero for that component.

The maximum OI formula is:

```text
OI base = qualifying revenue * configured revenue rate
        + impact points * configured amount per point
        + applicable fixed bonuses

Maximum OI = round(OI base * country multiplier * value-chain multiplier, 2)
```

Revenue contributes only when it meets `OI_Revenue_Threshold__c`. The existing youth-owned,
climate-smart, and gender-inclusive bonuses are preserved. A missing country or value-chain match
uses the neutral multiplier `1.0`.

The maximum FLC formula is:

```text
FLC rate = base rate
         + returning-borrower increment, when applicable
         + impact points * impact rate per point

Maximum FLC = round(loan amount * FLC rate, 2)
```

Quarterly earnings independently accrue the eligible components for every month-end balance in the
selected three-month quarter:

```text
Monthly OI  = balance * configured OI accrual rate * country multiplier * value-chain multiplier
Monthly FLC = balance * configured FLC accrual rate

Quarterly earnings = round(sum(monthly OI + monthly FLC), 2)
```

Country and value-chain adjustments are applied to OI because the case description associates those
adjustments with OI. They are not applied to FLC.

### 2. New Salesforce configuration

The configuration layer uses standard `Account` records as lenders and the following custom
metadata model:

- `Lender_Incentive_Config__c` stores the lender, active state, registration permission, independent
  OI/FLC eligibility, minimum loan amounts, revenue threshold/rate, impact values, FLC rates, and
  monthly accrual rates.
- `Incentive_Multiplier__c` is a master-detail child that stores a `Country` or `Value Chain`
  dimension, a case-insensitive match value, and a positive multiplier.
- `Loan__c` references the lender and contains the borrower and loan inputs.
- `Loan_Balance__c` stores a required balance and reporting month for quarterly accrual.
- `Incentive__c` stores the maximums and latest quarterly earnings for a loan. Its unique external
  loan key prevents duplicate incentive records.

Configuration fails closed. The service rejects a missing active configuration, multiple active
configurations for one lender, missing values required by an eligible component, invalid or duplicate
normalized multiplier entries, and unsupported multiplier dimensions. Validation rules additionally
require nonnegative configuration values, positive multipliers, and first-of-month balance dates.

The `Aceli_Incentive_Admin` permission set grants the custom object, field, and production Apex
access required to maintain and execute this configuration.

### 3. Dynamic application at registration and quarter-end

At loan registration, `IncentiveCalculator.calculateIncentives`:

1. Accepts one loan ID or a set of IDs and removes null/duplicate IDs.
2. Bulk-queries all loans, active lender configurations, multipliers, and existing incentives.
3. Rejects registration-disabled lenders and independently calculates maximum OI and FLC.
4. Updates the existing `Incentive__c` by Salesforce ID or inserts a new record. It also populates
   `Loan_Key__c`, so repeated execution updates the same record.

At quarter-end, `IncentiveCalculator.calculateQuarterlyEarnings`:

1. Requires a quarter start of January 1, April 1, July 1, or October 1.
2. Reads only balances within that three-month quarter and rejects duplicate loan/month balances.
3. Applies OI and FLC eligibility, thresholds, accrual rates, and OI multipliers independently.
4. Writes `Quarterly_Earnings__c` and `Accrual_Quarter_Start__c` to the same incentive record used at
   registration.

Both entry points operate on sets of loans with queries and DML outside loops. The integration suite
proves a 200-loan transaction and repeated, idempotent execution.

## Design

- Standard `Account` records represent lenders.
- `Loan__c` stores loan inputs and references the lender.
- `Loan_Balance__c` stores one balance per loan/reporting month.
- `Lender_Incentive_Config__c` stores independent registration, OI, and FLC eligibility plus rates.
- `Incentive_Multiplier__c` stores administrator-maintained country or value-chain multipliers.
- `Incentive__c.Loan_Key__c` is a unique external ID that prevents duplicate loan incentives;
  existing records are updated by Salesforce ID so legacy rows with a blank key are migrated safely.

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
