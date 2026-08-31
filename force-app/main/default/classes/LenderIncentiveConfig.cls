public class LenderIncentiveConfig {
    public Id configId { get; private set; }
    public Id lenderId { get; private set; }
    public Boolean canRegister { get; private set; }
    public Boolean oiEligible { get; private set; }
    public Boolean flcEligible { get; private set; }

    public Decimal minimumOILoanAmount { get; private set; }
    public Decimal minimumFLCLoanAmount { get; private set; }
    public Decimal oiRevenueThreshold { get; private set; }
    public Decimal oiRevenueRate { get; private set; }
    public Decimal oiImpactAmountPerPoint { get; private set; }
    public Decimal flcBaseRate { get; private set; }
    public Decimal flcReturningIncrement { get; private set; }
    public Decimal flcImpactRatePerPoint { get; private set; }
    public Decimal oiMonthlyAccrualRate { get; private set; }
    public Decimal flcMonthlyAccrualRate { get; private set; }

    private Map<String, Decimal> countryMultipliers;
    private Map<String, Decimal> valueChainMultipliers;

    public LenderIncentiveConfig(Lender_Incentive_Config__c source) {
        configId = source.Id;
        lenderId = source.Lender__c;
        canRegister = source.Can_Register__c == true;
        oiEligible = source.OI_Eligible__c == true;
        flcEligible = source.FLC_Eligible__c == true;

        minimumOILoanAmount = zeroIfNull(source.Minimum_OI_Loan_Amount__c);
        minimumFLCLoanAmount = zeroIfNull(source.Minimum_FLC_Loan_Amount__c);
        oiRevenueThreshold = zeroIfNull(source.OI_Revenue_Threshold__c);
        oiRevenueRate = percentToRate(source.OI_Revenue_Rate__c);
        oiImpactAmountPerPoint = zeroIfNull(source.OI_Impact_Amount_Per_Point__c);
        flcBaseRate = percentToRate(source.FLC_Base_Rate__c);
        flcReturningIncrement = percentToRate(source.FLC_Returning_Increment__c);
        flcImpactRatePerPoint = percentToRate(source.FLC_Impact_Rate_Per_Point__c);
        oiMonthlyAccrualRate = percentToRate(source.OI_Monthly_Accrual_Rate__c);
        flcMonthlyAccrualRate = percentToRate(source.FLC_Monthly_Accrual_Rate__c);

        countryMultipliers = new Map<String, Decimal>();
        valueChainMultipliers = new Map<String, Decimal>();
    }

    public void addCountryMultiplier(String matchValue, Decimal multiplier) {
        countryMultipliers.put(normalizeKey(matchValue), multiplier);
    }

    public void addValueChainMultiplier(String matchValue, Decimal multiplier) {
        valueChainMultipliers.put(normalizeKey(matchValue), multiplier);
    }

    public Boolean hasCountryMultiplier(String matchValue) {
        return countryMultipliers.containsKey(normalizeKey(matchValue));
    }

    public Boolean hasValueChainMultiplier(String matchValue) {
        return valueChainMultipliers.containsKey(normalizeKey(matchValue));
    }

    public Decimal getCountryMultiplier(String country) {
        String key = normalizeKey(country);
        return countryMultipliers.containsKey(key) ? countryMultipliers.get(key) : 1;
    }

    public Decimal getValueChainMultiplier(String valueChain) {
        String key = normalizeKey(valueChain);
        return valueChainMultipliers.containsKey(key) ? valueChainMultipliers.get(key) : 1;
    }

    public static String normalizeKey(String value) {
        return String.isBlank(value) ? '' : value.trim().toLowerCase();
    }

    private static Decimal zeroIfNull(Decimal value) {
        return value == null ? 0 : value;
    }

    private static Decimal percentToRate(Decimal percentValue) {
        return percentValue == null ? 0 : percentValue / 100;
    }
}
