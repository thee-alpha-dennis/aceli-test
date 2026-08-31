public with sharing class LenderIncentiveConfigService {
    public class ConfigurationException extends Exception {}

    public static Map<Id, LenderIncentiveConfig> getByLenderIds(Set<Id> lenderIds) {
        Map<Id, LenderIncentiveConfig> configsByLender = new Map<Id, LenderIncentiveConfig>();
        if (lenderIds == null || lenderIds.isEmpty()) {
            return configsByLender;
        }

        Map<Id, LenderIncentiveConfig> configsById = new Map<Id, LenderIncentiveConfig>();
        for (Lender_Incentive_Config__c source : [
            SELECT Id, Lender__c, Can_Register__c, OI_Eligible__c, FLC_Eligible__c,
                   Minimum_OI_Loan_Amount__c, Minimum_FLC_Loan_Amount__c,
                   OI_Revenue_Threshold__c, OI_Revenue_Rate__c,
                   OI_Impact_Amount_Per_Point__c, FLC_Base_Rate__c,
                   FLC_Returning_Increment__c, FLC_Impact_Rate_Per_Point__c,
                   OI_Monthly_Accrual_Rate__c, FLC_Monthly_Accrual_Rate__c
            FROM Lender_Incentive_Config__c
            WHERE Active__c = true AND Lender__c IN :lenderIds
        ]) {
            if (configsByLender.containsKey(source.Lender__c)) {
                throw new ConfigurationException(
                    'Multiple active incentive configurations exist for lender ' + source.Lender__c + '.'
                );
            }

            validateRequiredValues(source);
            LenderIncentiveConfig config = new LenderIncentiveConfig(source);
            configsByLender.put(source.Lender__c, config);
            configsById.put(source.Id, config);
        }

        for (Id lenderId : lenderIds) {
            if (!configsByLender.containsKey(lenderId)) {
                throw new ConfigurationException(
                    'No active incentive configuration exists for lender ' + lenderId + '.'
                );
            }
        }

        if (!configsById.isEmpty()) {
            addMultipliers(configsById);
        }
        return configsByLender;
    }

    private static void addMultipliers(Map<Id, LenderIncentiveConfig> configsById) {
        for (Incentive_Multiplier__c multiplier : [
            SELECT Lender_Config__c, Dimension__c, Match_Value__c, Multiplier__c
            FROM Incentive_Multiplier__c
            WHERE Lender_Config__c IN :configsById.keySet()
        ]) {
            if (String.isBlank(multiplier.Match_Value__c) ||
                multiplier.Multiplier__c == null || multiplier.Multiplier__c <= 0) {
                throw new ConfigurationException('Multiplier records require a match value and a positive multiplier.');
            }

            LenderIncentiveConfig config = configsById.get(multiplier.Lender_Config__c);
            if (multiplier.Dimension__c == 'Country') {
                if (config.hasCountryMultiplier(multiplier.Match_Value__c)) {
                    throw new ConfigurationException(
                        'Duplicate country multiplier for ' + multiplier.Match_Value__c + '.'
                    );
                }
                config.addCountryMultiplier(multiplier.Match_Value__c, multiplier.Multiplier__c);
            } else if (multiplier.Dimension__c == 'Value Chain') {
                if (config.hasValueChainMultiplier(multiplier.Match_Value__c)) {
                    throw new ConfigurationException(
                        'Duplicate value-chain multiplier for ' + multiplier.Match_Value__c + '.'
                    );
                }
                config.addValueChainMultiplier(multiplier.Match_Value__c, multiplier.Multiplier__c);
            } else {
                throw new ConfigurationException('Unsupported multiplier dimension: ' + multiplier.Dimension__c + '.');
            }
        }
    }

    private static void validateRequiredValues(Lender_Incentive_Config__c source) {
        if (source.OI_Eligible__c == true && (
            source.Minimum_OI_Loan_Amount__c == null ||
            source.OI_Revenue_Threshold__c == null ||
            source.OI_Revenue_Rate__c == null ||
            source.OI_Impact_Amount_Per_Point__c == null ||
            source.OI_Monthly_Accrual_Rate__c == null
        )) {
            throw new ConfigurationException(
                'OI-eligible configuration ' + source.Id + ' is missing required OI values.'
            );
        }

        if (source.FLC_Eligible__c == true && (
            source.Minimum_FLC_Loan_Amount__c == null ||
            source.FLC_Base_Rate__c == null ||
            source.FLC_Returning_Increment__c == null ||
            source.FLC_Impact_Rate_Per_Point__c == null ||
            source.FLC_Monthly_Accrual_Rate__c == null
        )) {
            throw new ConfigurationException(
                'FLC-eligible configuration ' + source.Id + ' is missing required FLC values.'
            );
        }
    }
}
