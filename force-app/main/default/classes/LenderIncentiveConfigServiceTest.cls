@IsTest
private class LenderIncentiveConfigServiceTest {
    @IsTest
    static void rejectsMultipleActiveConfigurations() {
        Account lender = new Account(Name = 'Duplicate Config Lender');
        insert lender;
        insert new List<Lender_Incentive_Config__c>{
            validConfig(lender.Id, 'First'),
            validConfig(lender.Id, 'Second')
        };

        Boolean failed = false;
        try {
            LenderIncentiveConfigService.getByLenderIds(new Set<Id>{ lender.Id });
        } catch (LenderIncentiveConfigService.ConfigurationException error) {
            failed = true;
            System.assert(error.getMessage().contains('Multiple active'));
        }
        System.assert(failed, 'Duplicate active configurations must fail closed.');
    }

    @IsTest
    static void rejectsDuplicateNormalizedMultipliers() {
        Account lender = new Account(Name = 'Duplicate Multiplier Lender');
        insert lender;
        Lender_Incentive_Config__c config = validConfig(lender.Id, 'Config');
        insert config;
        insert new List<Incentive_Multiplier__c>{
            new Incentive_Multiplier__c(
                Lender_Config__c = config.Id,
                Dimension__c = 'Country',
                Match_Value__c = 'Kenya',
                Multiplier__c = 1.1
            ),
            new Incentive_Multiplier__c(
                Lender_Config__c = config.Id,
                Dimension__c = 'Country',
                Match_Value__c = ' kenya ',
                Multiplier__c = 1.2
            )
        };

        Boolean failed = false;
        try {
            LenderIncentiveConfigService.getByLenderIds(new Set<Id>{ lender.Id });
        } catch (LenderIncentiveConfigService.ConfigurationException error) {
            failed = true;
            System.assert(error.getMessage().contains('Duplicate country multiplier'));
        }
        System.assert(failed, 'Duplicate normalized multiplier keys must fail closed.');
    }

    @IsTest
    static void rejectsIncompleteEligibleConfiguration() {
        Account lender = new Account(Name = 'Incomplete Config Lender');
        insert lender;
        insert new Lender_Incentive_Config__c(
            Name = 'Incomplete',
            Lender__c = lender.Id,
            Active__c = true,
            Can_Register__c = true,
            OI_Eligible__c = true,
            FLC_Eligible__c = false
        );

        Boolean failed = false;
        try {
            LenderIncentiveConfigService.getByLenderIds(new Set<Id>{ lender.Id });
        } catch (LenderIncentiveConfigService.ConfigurationException error) {
            failed = true;
            System.assert(error.getMessage().contains('missing required OI values'));
        }
        System.assert(failed, 'Eligible configurations require complete calculation values.');
    }

    private static Lender_Incentive_Config__c validConfig(Id lenderId, String name) {
        return new Lender_Incentive_Config__c(
            Name = name,
            Lender__c = lenderId,
            Active__c = true,
            Can_Register__c = true,
            OI_Eligible__c = true,
            FLC_Eligible__c = true,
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
    }
}
