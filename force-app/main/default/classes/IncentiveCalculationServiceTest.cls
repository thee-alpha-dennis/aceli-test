@IsTest
private class IncentiveCalculationServiceTest {
    @IsTest
    static void calculatesConfiguredMaximums() {
        LenderIncentiveConfig config = configured(true, true);
        config.addCountryMultiplier('Kenya', 1.1);
        config.addValueChainMultiplier('Coffee', 1.2);
        Loan__c loan = sampleLoan();

        System.assertEquals(
            Decimal.valueOf('3300.01'),
            IncentiveCalculationService.calculateMaxOI(loan, config),
            'OI should include revenue, impact, youth bonus, and both multipliers.'
        );
        System.assertEquals(
            Decimal.valueOf('6000.00'),
            IncentiveCalculationService.calculateMaxFLC(loan, config),
            'FLC should include base, returning, and per-point impact rates.'
        );
    }

    @IsTest
    static void enforcesThresholdBoundaryAndIndependentEligibility() {
        LenderIncentiveConfig bothEligible = configured(true, true);
        Loan__c loan = sampleLoan();
        loan.Bonuses__c = null;
        loan.Impact_Points__c = null;
        loan.Loan_Amount__c = 14999.99;

        System.assertEquals(0, IncentiveCalculationService.calculateMaxOI(loan, bothEligible));
        loan.Loan_Amount__c = 15000;
        System.assertEquals(
            Decimal.valueOf('1500.00'),
            IncentiveCalculationService.calculateMaxOI(loan, bothEligible),
            'The exact configured threshold must qualify.'
        );

        LenderIncentiveConfig flcOnly = configured(false, true);
        System.assertEquals(0, IncentiveCalculationService.calculateMaxOI(loan, flcOnly));
        System.assertEquals(
            Decimal.valueOf('750.00'),
            IncentiveCalculationService.calculateMaxFLC(loan, flcOnly),
            'FLC remains independently eligible.'
        );

        LenderIncentiveConfig neither = configured(false, false);
        System.assertEquals(0, IncentiveCalculationService.calculateMaxOI(loan, neither));
        System.assertEquals(0, IncentiveCalculationService.calculateMaxFLC(loan, neither));
    }

    @IsTest
    static void calculatesThreeMonthQuarterAndNeutralDefaults() {
        LenderIncentiveConfig config = configured(true, true);
        config.addCountryMultiplier('Kenya', 1.1);
        config.addValueChainMultiplier('Coffee', 1.2);
        List<Loan_Balance__c> balances = new List<Loan_Balance__c>{
            new Loan_Balance__c(End_of_Month_Balance__c = 10000),
            new Loan_Balance__c(End_of_Month_Balance__c = 10000),
            new Loan_Balance__c(End_of_Month_Balance__c = 10000)
        };

        System.assertEquals(
            Decimal.valueOf('4026.00'),
            IncentiveCalculationService.calculateQuarterlyEarnings(sampleLoan(), balances, config)
        );
        System.assertEquals(
            0,
            IncentiveCalculationService.calculateQuarterlyEarnings(
                sampleLoan(),
                new List<Loan_Balance__c>(),
                config
            )
        );
        System.assertEquals(1, config.getCountryMultiplier('Tanzania'));
        System.assertEquals(1, config.getValueChainMultiplier('Dairy'));
    }

    @IsTest
    static void preservesAllBonusesAndRevenueThresholdBehavior() {
        LenderIncentiveConfig config = configured(true, false);
        Loan__c loan = sampleLoan();
        loan.Revenue__c = 999999;
        loan.Impact_Points__c = null;
        loan.Bonuses__c = null;
        System.assertEquals(0, IncentiveCalculationService.calculateMaxOI(loan, config));

        loan.Bonuses__c = '{"youth_owned":false,"climate_smart":true,"gender_inclusive":true}';
        System.assertEquals(
            Decimal.valueOf('3500.00'),
            IncentiveCalculationService.calculateMaxOI(loan, config),
            'Climate-smart and gender-inclusive bonuses must be preserved.'
        );

        loan.Loan_Amount__c = null;
        System.assertEquals(0, IncentiveCalculationService.calculateMaxOI(loan, config));
    }

    @IsTest
    static void accruesOIAndFLCIndependently() {
        Loan__c loan = sampleLoan();
        List<Loan_Balance__c> oneMonth = new List<Loan_Balance__c>{
            new Loan_Balance__c(End_of_Month_Balance__c = 10000)
        };

        System.assertEquals(
            Decimal.valueOf('600.00'),
            IncentiveCalculationService.calculateQuarterlyEarnings(
                loan,
                oneMonth,
                configured(true, false)
            )
        );
        System.assertEquals(
            Decimal.valueOf('550.00'),
            IncentiveCalculationService.calculateQuarterlyEarnings(
                loan,
                oneMonth,
                configured(false, true)
            )
        );
    }

    @IsTest
    static void rejectsMalformedBonusJsonAndNegativeBalances() {
        Loan__c badBonusLoan = sampleLoan();
        badBonusLoan.Bonuses__c = '{not-json';
        Boolean bonusFailed = false;
        try {
            IncentiveCalculationService.calculateMaxOI(badBonusLoan, configured(true, true));
        } catch (IncentiveCalculationService.CalculationException error) {
            bonusFailed = true;
            System.assert(error.getMessage().contains('Invalid bonus JSON'));
        }
        System.assert(bonusFailed, 'Malformed bonus JSON must be surfaced.');

        Boolean balanceFailed = false;
        try {
            IncentiveCalculationService.calculateQuarterlyEarnings(
                sampleLoan(),
                new List<Loan_Balance__c>{
                    new Loan_Balance__c(End_of_Month_Balance__c = -1)
                },
                configured(true, true)
            );
        } catch (IncentiveCalculationService.CalculationException error) {
            balanceFailed = true;
        }
        System.assert(balanceFailed, 'Negative balances must be rejected.');
    }

    private static Loan__c sampleLoan() {
        return new Loan__c(
            Loan_Amount__c = 100000,
            Borrower_Status_New__c = 'Returning',
            Impact_Points__c = 2,
            Bonuses__c = '{"youth_owned":true,"climate_smart":false,"gender_inclusive":false}',
            Revenue__c = 1000000,
            Country_New__c = 'Kenya',
            Value_Chain__c = 'Coffee'
        );
    }

    private static LenderIncentiveConfig configured(Boolean oiEligible, Boolean flcEligible) {
        return new LenderIncentiveConfig(new Lender_Incentive_Config__c(
            Can_Register__c = true,
            OI_Eligible__c = oiEligible,
            FLC_Eligible__c = flcEligible,
            Minimum_OI_Loan_Amount__c = 15000,
            Minimum_FLC_Loan_Amount__c = 0,
            OI_Revenue_Threshold__c = 1000000,
            OI_Revenue_Rate__c = 0.15,
            OI_Impact_Amount_Per_Point__c = 0.005,
            FLC_Base_Rate__c = 4,
            FLC_Returning_Increment__c = 1,
            FLC_Impact_Rate_Per_Point__c = 0.5,
            OI_Monthly_Accrual_Rate__c = 6,
            FLC_Monthly_Accrual_Rate__c = 5.5
        ));
    }
}
