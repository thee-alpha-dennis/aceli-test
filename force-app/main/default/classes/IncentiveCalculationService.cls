public class IncentiveCalculationService {
    private static final Decimal YOUTH_OWNED_BONUS = 1000;
    private static final Decimal CLIMATE_SMART_BONUS = 2000;
    private static final Decimal GENDER_INCLUSIVE_BONUS = 1500;

    public class CalculationException extends Exception {}

    public static Decimal calculateMaxOI(Loan__c loan, LenderIncentiveConfig config) {
        if (loan == null || config == null || !config.oiEligible || !meetsOIThreshold(loan, config)) {
            return 0;
        }

        Decimal amount = 0;
        if (loan.Revenue__c != null && loan.Revenue__c >= config.oiRevenueThreshold) {
            amount += loan.Revenue__c * config.oiRevenueRate;
        }

        amount += zeroIfNull(loan.Impact_Points__c) * config.oiImpactAmountPerPoint;

        Map<String, Boolean> bonuses = deserializeBonuses(loan.Bonuses__c, loan.Id);
        if (getBonusValue(bonuses, 'youth_owned')) {
            amount += YOUTH_OWNED_BONUS;
        }
        if (getBonusValue(bonuses, 'climate_smart')) {
            amount += CLIMATE_SMART_BONUS;
        }
        if (getBonusValue(bonuses, 'gender_inclusive')) {
            amount += GENDER_INCLUSIVE_BONUS;
        }

        amount *= config.getCountryMultiplier(loan.Country_New__c);
        amount *= config.getValueChainMultiplier(loan.Value_Chain__c);
        return currency(amount);
    }

    public static Decimal calculateMaxFLC(Loan__c loan, LenderIncentiveConfig config) {
        if (loan == null || config == null || !config.flcEligible || !meetsFLCThreshold(loan, config)) {
            return 0;
        }

        Decimal rate = config.flcBaseRate;
        if (loan.Borrower_Status_New__c == 'Returning') {
            rate += config.flcReturningIncrement;
        }
        rate += zeroIfNull(loan.Impact_Points__c) * config.flcImpactRatePerPoint;
        return currency(loan.Loan_Amount__c * rate);
    }

    public static Decimal calculateQuarterlyEarnings(
        Loan__c loan,
        List<Loan_Balance__c> balances,
        LenderIncentiveConfig config
    ) {
        if (loan == null || config == null || balances == null || balances.isEmpty()) {
            return 0;
        }

        Boolean accrueOI = config.oiEligible && meetsOIThreshold(loan, config);
        Boolean accrueFLC = config.flcEligible && meetsFLCThreshold(loan, config);
        if (!accrueOI && !accrueFLC) {
            return 0;
        }

        Decimal oiMultiplier = config.getCountryMultiplier(loan.Country_New__c) *
            config.getValueChainMultiplier(loan.Value_Chain__c);
        Decimal total = 0;

        for (Loan_Balance__c balance : balances) {
            if (balance.End_of_Month_Balance__c == null || balance.End_of_Month_Balance__c < 0) {
                throw new CalculationException('Month-end balances must be present and nonnegative.');
            }

            if (accrueOI) {
                total += balance.End_of_Month_Balance__c * config.oiMonthlyAccrualRate * oiMultiplier;
            }
            if (accrueFLC) {
                total += balance.End_of_Month_Balance__c * config.flcMonthlyAccrualRate;
            }
        }
        return currency(total);
    }

    public static Boolean getBonusValue(Map<String, Boolean> bonuses, String key) {
        return bonuses != null && bonuses.containsKey(key) && bonuses.get(key) == true;
    }

    private static Boolean meetsOIThreshold(Loan__c loan, LenderIncentiveConfig config) {
        return loan.Loan_Amount__c != null && loan.Loan_Amount__c >= config.minimumOILoanAmount;
    }

    private static Boolean meetsFLCThreshold(Loan__c loan, LenderIncentiveConfig config) {
        return loan.Loan_Amount__c != null && loan.Loan_Amount__c >= config.minimumFLCLoanAmount;
    }

    private static Map<String, Boolean> deserializeBonuses(String serializedBonuses, Id loanId) {
        if (String.isBlank(serializedBonuses)) {
            return new Map<String, Boolean>();
        }

        try {
            return (Map<String, Boolean>) JSON.deserialize(
                serializedBonuses,
                Map<String, Boolean>.class
            );
        } catch (Exception error) {
            throw new CalculationException(
                'Invalid bonus JSON for loan ' + String.valueOf(loanId) + ': ' + error.getMessage()
            );
        }
    }

    private static Decimal zeroIfNull(Decimal value) {
        return value == null ? 0 : value;
    }

    private static Decimal currency(Decimal value) {
        return value.setScale(2, RoundingMode.HALF_UP);
    }
}
