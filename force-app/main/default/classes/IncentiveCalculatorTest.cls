@IsTest
private class IncentiveCalculatorTest {
    @IsTest
    static void createsUpdatesAndAccruesOnTheSameRecord() {
        Account lender = new Account(Name = 'Eligible Lender');
        insert lender;
        Lender_Incentive_Config__c config = insertConfig(lender.Id, true, true, true);
        insert new List<Incentive_Multiplier__c>{
            new Incentive_Multiplier__c(
                Lender_Config__c = config.Id,
                Dimension__c = 'Country',
                Match_Value__c = 'Kenya',
                Multiplier__c = 1.1
            ),
            new Incentive_Multiplier__c(
                Lender_Config__c = config.Id,
                Dimension__c = 'Value Chain',
                Match_Value__c = 'Coffee',
                Multiplier__c = 1.2
            )
        };
        Loan__c loan = insertLoan(lender.Id);
        insert new List<Loan_Balance__c>{
            balance(loan.Id, Date.newInstance(2026, 1, 1), 10000),
            balance(loan.Id, Date.newInstance(2026, 2, 1), 10000),
            balance(loan.Id, Date.newInstance(2026, 3, 1), 10000),
            balance(loan.Id, Date.newInstance(2026, 4, 1), 999999)
        };

        Test.startTest();
        IncentiveCalculator.calculateIncentives(loan.Id);
        IncentiveCalculator.calculateIncentives(loan.Id);
        IncentiveCalculator.calculateQuarterlyEarnings(loan.Id, Date.newInstance(2026, 1, 1));
        Test.stopTest();

        List<Incentive__c> incentives = [
            SELECT Loan__c, Loan_Key__c, Max_OI__c, Max_FLC__c,
                   Quarterly_Earnings__c, Accrual_Quarter_Start__c
            FROM Incentive__c
            WHERE Loan__c = :loan.Id
        ];
        System.assertEquals(1, incentives.size(), 'Repeated execution must not create duplicates.');
        System.assertEquals(String.valueOf(loan.Id), incentives[0].Loan_Key__c);
        System.assertEquals(Decimal.valueOf('3300.01'), incentives[0].Max_OI__c);
        System.assertEquals(Decimal.valueOf('6000.00'), incentives[0].Max_FLC__c);
        System.assertEquals(Decimal.valueOf('4026.00'), incentives[0].Quarterly_Earnings__c);
        System.assertEquals(Date.newInstance(2026, 1, 1), incentives[0].Accrual_Quarter_Start__c);
    }

    @IsTest
    static void updatesAnExistingRecordThatHasNoExternalKey() {
        Account lender = new Account(Name = 'Existing Incentive Lender');
        insert lender;
        insertConfig(lender.Id, true, true, true);
        Loan__c loan = insertLoan(lender.Id);
        Incentive__c existing = new Incentive__c(Loan__c = loan.Id);
        insert existing;

        Test.startTest();
        IncentiveCalculator.calculateIncentives(loan.Id);
        Test.stopTest();

        System.assertEquals(1, [SELECT COUNT() FROM Incentive__c WHERE Loan__c = :loan.Id]);
        Incentive__c updated = [SELECT Id, Loan_Key__c FROM Incentive__c WHERE Loan__c = :loan.Id];
        System.assertEquals(existing.Id, updated.Id);
        System.assertEquals(String.valueOf(loan.Id), updated.Loan_Key__c);
    }

    @IsTest
    static void rejectsMissingConfigurationAndRegistrationDisabled() {
        Account missingConfigLender = new Account(Name = 'Missing Configuration');
        Account disabledLender = new Account(Name = 'Registration Disabled');
        insert new List<Account>{ missingConfigLender, disabledLender };
        Loan__c missingConfigLoan = insertLoan(missingConfigLender.Id);
        Loan__c disabledLoan = insertLoan(disabledLender.Id);
        insertConfig(disabledLender.Id, false, true, true);

        Boolean missingFailed = false;
        try {
            IncentiveCalculator.calculateIncentives(missingConfigLoan.Id);
        } catch (LenderIncentiveConfigService.ConfigurationException error) {
            missingFailed = true;
        }
        System.assert(missingFailed, 'Missing configuration must fail closed.');

        Boolean disabledFailed = false;
        try {
            IncentiveCalculator.calculateIncentives(disabledLoan.Id);
        } catch (IncentiveCalculator.IncentiveCalculatorException error) {
            disabledFailed = true;
        }
        System.assert(disabledFailed, 'Registration-disabled lenders must be rejected.');
        System.assertEquals(0, [SELECT COUNT() FROM Incentive__c]);
    }

    @IsTest
    static void processesTwoHundredLoansInOneTransaction() {
        Account lender = new Account(Name = 'Bulk Lender');
        insert lender;
        insertConfig(lender.Id, true, true, true);
        List<Loan__c> loans = new List<Loan__c>();
        for (Integer index = 0; index < 200; index++) {
            loans.add(new Loan__c(
                Lender__c = lender.Id,
                Loan_Amount__c = 100000,
                Borrower_Status_New__c = Math.mod(index, 2) == 0 ? 'New' : 'Returning',
                Impact_Points__c = 1,
                Revenue__c = 1000000,
                Country_New__c = 'Other',
                Value_Chain__c = 'Other'
            ));
        }
        insert loans;
        Set<Id> loanIds = new Map<Id, Loan__c>(loans).keySet();

        Test.startTest();
        IncentiveCalculator.calculateIncentives(loanIds);
        Integer queryCount = Limits.getQueries();
        Integer dmlCount = Limits.getDmlStatements();
        Test.stopTest();

        System.assertEquals(200, [SELECT COUNT() FROM Incentive__c]);
        System.assert(queryCount <= 5, 'Bulk registration should use a fixed small number of queries.');
        System.assert(dmlCount <= 1, 'Bulk registration should use one DML statement.');
    }

    @IsTest
    static void validatesQuarterStart() {
        Boolean failed = false;
        try {
            IncentiveCalculator.calculateQuarterlyEarnings(
                new Set<Id>(),
                Date.newInstance(2026, 2, 1)
            );
        } catch (IncentiveCalculator.IncentiveCalculatorException error) {
            failed = true;
        }
        System.assert(failed, 'Quarter start must be validated before querying.');
    }

    private static Lender_Incentive_Config__c insertConfig(
        Id lenderId,
        Boolean canRegister,
        Boolean oiEligible,
        Boolean flcEligible
    ) {
        Lender_Incentive_Config__c config = new Lender_Incentive_Config__c(
            Name = 'Configuration ' + String.valueOf(lenderId),
            Lender__c = lenderId,
            Active__c = true,
            Can_Register__c = canRegister,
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
        );
        insert config;
        return config;
    }

    private static Loan__c insertLoan(Id lenderId) {
        Loan__c loan = new Loan__c(
            Lender__c = lenderId,
            Loan_Amount__c = 100000,
            Borrower_Status_New__c = 'Returning',
            Impact_Points__c = 2,
            Bonuses__c = '{"youth_owned":true,"climate_smart":false,"gender_inclusive":false}',
            Revenue__c = 1000000,
            Country_New__c = 'Kenya',
            Value_Chain__c = 'Coffee'
        );
        insert loan;
        return loan;
    }

    private static Loan_Balance__c balance(Id loanId, Date month, Decimal amount) {
        return new Loan_Balance__c(
            Loan__c = loanId,
            Balance_Month__c = month,
            End_of_Month_Balance__c = amount
        );
    }
}
