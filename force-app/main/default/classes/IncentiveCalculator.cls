public with sharing class IncentiveCalculator {
    public class IncentiveCalculatorException extends Exception {}

    public static void calculateIncentives(Id loanId) {
        calculateIncentives(new Set<Id>{ loanId });
    }

    public static void calculateIncentives(Set<Id> requestedLoanIds) {
        Set<Id> loanIds = cleanLoanIds(requestedLoanIds);
        if (loanIds.isEmpty()) {
            return;
        }

        Map<Id, Loan__c> loansById = queryLoans(loanIds);
        Map<Id, LenderIncentiveConfig> configsByLender = getConfigsForLoans(loansById.values());
        Map<Id, Incentive__c> incentivesByLoan = queryExistingIncentives(loanIds);
        List<Incentive__c> incentivesToSave = new List<Incentive__c>();

        for (Loan__c loan : loansById.values()) {
            LenderIncentiveConfig config = configsByLender.get(loan.Lender__c);
            if (!config.canRegister) {
                throw new IncentiveCalculatorException(
                    'Lender ' + loan.Lender__c + ' is not permitted to register loans.'
                );
            }

            Incentive__c incentive = incentivesByLoan.get(loan.Id);
            if (incentive == null) {
                incentive = new Incentive__c(Loan__c = loan.Id);
            }
            incentive.Loan_Key__c = String.valueOf(loan.Id);
            incentive.Max_OI__c = IncentiveCalculationService.calculateMaxOI(loan, config);
            incentive.Max_FLC__c = IncentiveCalculationService.calculateMaxFLC(loan, config);
            incentivesToSave.add(incentive);
        }

        // Existing incentives already carry their Salesforce Id; new incentives do not.
        // A regular upsert therefore updates legacy rows whose Loan_Key__c was blank
        // and inserts new rows without treating an existing Id as an external-key insert.
        upsert incentivesToSave;
    }

    public static void calculateQuarterlyEarnings(Id loanId, Date quarterStart) {
        calculateQuarterlyEarnings(new Set<Id>{ loanId }, quarterStart);
    }

    public static void calculateQuarterlyEarnings(Set<Id> requestedLoanIds, Date quarterStart) {
        validateQuarterStart(quarterStart);
        Set<Id> loanIds = cleanLoanIds(requestedLoanIds);
        if (loanIds.isEmpty()) {
            return;
        }

        Map<Id, Loan__c> loansById = queryLoans(loanIds);
        Map<Id, LenderIncentiveConfig> configsByLender = getConfigsForLoans(loansById.values());
        Map<Id, List<Loan_Balance__c>> balancesByLoan = queryQuarterBalances(loanIds, quarterStart);
        Map<Id, Incentive__c> incentivesByLoan = queryExistingIncentives(loanIds);
        List<Incentive__c> incentivesToSave = new List<Incentive__c>();

        for (Loan__c loan : loansById.values()) {
            LenderIncentiveConfig config = configsByLender.get(loan.Lender__c);
            List<Loan_Balance__c> balances = balancesByLoan.get(loan.Id);
            if (balances == null) {
                balances = new List<Loan_Balance__c>();
            }

            Incentive__c incentive = incentivesByLoan.get(loan.Id);
            if (incentive == null) {
                incentive = new Incentive__c(
                    Loan__c = loan.Id,
                    Max_OI__c = IncentiveCalculationService.calculateMaxOI(loan, config),
                    Max_FLC__c = IncentiveCalculationService.calculateMaxFLC(loan, config)
                );
            }
            incentive.Loan_Key__c = String.valueOf(loan.Id);
            incentive.Quarterly_Earnings__c = IncentiveCalculationService.calculateQuarterlyEarnings(
                loan,
                balances,
                config
            );
            incentive.Accrual_Quarter_Start__c = quarterStart;
            incentivesToSave.add(incentive);
        }

        upsert incentivesToSave;
    }

    private static Map<Id, Loan__c> queryLoans(Set<Id> loanIds) {
        Map<Id, Loan__c> loansById = new Map<Id, Loan__c>([
            SELECT Id, Lender__c, Loan_Amount__c, Borrower_Status_New__c,
                   Impact_Points__c, Bonuses__c, Revenue__c,
                   Country_New__c, Value_Chain__c
            FROM Loan__c
            WHERE Id IN :loanIds
        ]);
        if (loansById.size() != loanIds.size()) {
            throw new IncentiveCalculatorException('One or more requested loans do not exist or are inaccessible.');
        }
        return loansById;
    }

    private static Map<Id, LenderIncentiveConfig> getConfigsForLoans(List<Loan__c> loans) {
        Set<Id> lenderIds = new Set<Id>();
        for (Loan__c loan : loans) {
            if (loan.Lender__c == null) {
                throw new IncentiveCalculatorException('Loan ' + loan.Id + ' does not have a lender.');
            }
            lenderIds.add(loan.Lender__c);
        }
        return LenderIncentiveConfigService.getByLenderIds(lenderIds);
    }

    private static Map<Id, List<Loan_Balance__c>> queryQuarterBalances(
        Set<Id> loanIds,
        Date quarterStart
    ) {
        Date quarterEndExclusive = quarterStart.addMonths(3);
        Map<Id, List<Loan_Balance__c>> balancesByLoan = new Map<Id, List<Loan_Balance__c>>();
        Map<Id, Set<Date>> monthsByLoan = new Map<Id, Set<Date>>();
        for (Loan_Balance__c balance : [
            SELECT Loan__c, End_of_Month_Balance__c, Balance_Month__c
            FROM Loan_Balance__c
            WHERE Loan__c IN :loanIds
              AND Balance_Month__c >= :quarterStart
              AND Balance_Month__c < :quarterEndExclusive
            ORDER BY Balance_Month__c
        ]) {
            if (!monthsByLoan.containsKey(balance.Loan__c)) {
                monthsByLoan.put(balance.Loan__c, new Set<Date>());
            }
            if (monthsByLoan.get(balance.Loan__c).contains(balance.Balance_Month__c)) {
                throw new IncentiveCalculatorException(
                    'Multiple balances exist for loan ' + balance.Loan__c +
                    ' and month ' + String.valueOf(balance.Balance_Month__c) + '.'
                );
            }
            monthsByLoan.get(balance.Loan__c).add(balance.Balance_Month__c);

            if (!balancesByLoan.containsKey(balance.Loan__c)) {
                balancesByLoan.put(balance.Loan__c, new List<Loan_Balance__c>());
            }
            balancesByLoan.get(balance.Loan__c).add(balance);
        }
        return balancesByLoan;
    }

    private static Map<Id, Incentive__c> queryExistingIncentives(Set<Id> loanIds) {
        Map<Id, Incentive__c> incentivesByLoan = new Map<Id, Incentive__c>();
        for (Incentive__c incentive : [
            SELECT Id, Loan__c, Loan_Key__c, Max_OI__c, Max_FLC__c,
                   Quarterly_Earnings__c, Accrual_Quarter_Start__c
            FROM Incentive__c
            WHERE Loan__c IN :loanIds
        ]) {
            if (incentivesByLoan.containsKey(incentive.Loan__c)) {
                throw new IncentiveCalculatorException(
                    'Multiple incentive records exist for loan ' + incentive.Loan__c + '.'
                );
            }
            incentivesByLoan.put(incentive.Loan__c, incentive);
        }
        return incentivesByLoan;
    }

    private static Set<Id> cleanLoanIds(Set<Id> requestedLoanIds) {
        Set<Id> loanIds = new Set<Id>();
        if (requestedLoanIds != null) {
            for (Id loanId : requestedLoanIds) {
                if (loanId != null) {
                    loanIds.add(loanId);
                }
            }
        }
        return loanIds;
    }

    private static void validateQuarterStart(Date quarterStart) {
        Set<Integer> validStartMonths = new Set<Integer>{ 1, 4, 7, 10 };
        if (quarterStart == null || quarterStart.day() != 1 || !validStartMonths.contains(quarterStart.month())) {
            throw new IncentiveCalculatorException('Quarter start must be the first day of January, April, July, or October.');
        }
    }
}
