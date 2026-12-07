# Personalized Financial Data — Implementation Plan

Wire real user-submitted financial data through the full stack so the MCP stress classifier gets actual values instead of hardcoded dummies, and the Groq risk report is personalized to the borrower.

## Proposed Changes

### Frontend Form

#### [MODIFY] [page.tsx](file:///c:/Users/utkar/OneDrive/Desktop/coding/PBL/contract-frontend/app/dashboard/page.tsx)

Add 8 fields above the PDF drop zone, all required:
- Age (18–70), Monthly Income ₹, Monthly EMI ₹, Loan Amount ₹, Tenure months, Credit Score (300–900)
- Employment Type (select: Salaried / Self-Employed / Business)
- Loan Type (select: Personal Loan / Home Loan / Car Loan / Two-Wheeler Loan / BNPL)

State: single `financialData` object. Validation: block upload + show error if any field is empty/invalid.

Pack all into `FormData` using the exact field names: [age](file:///c:/Users/utkar/OneDrive/Desktop/coding/PBL/contract-frontend/app/analysis/%5BtaskId%5D/page.tsx#16-19), `income`, `loan_amount`, `emi_amount`, `tenure_months`, `credit_score`, `employment_type`, `loan_type`.

---

#### [MODIFY] [api.ts](file:///c:/Users/utkar/OneDrive/Desktop/coding/PBL/contract-frontend/lib/api.ts)

Update [uploadContract(file, financialData)](file:///c:/Users/utkar/OneDrive/Desktop/coding/PBL/contract-frontend/lib/api.ts#125-152) to append the 8 fields into FormData alongside the file.

---

### Backend

#### [MODIFY] [app.py](file:///c:/Users/utkar/OneDrive/Desktop/coding/PBL/contract_Analyzer/flask_app/app.py)

In `/upload`: read `request.form` fields, pass as kwargs to `celery.send_task()`.

---

#### [MODIFY] [tasks.py](file:///c:/Users/utkar/OneDrive/Desktop/coding/PBL/contract_Analyzer/celery_worker/tasks.py)

1. Update [process_document()](file:///c:/Users/utkar/OneDrive/Desktop/coding/PBL/contract_Analyzer/celery_worker/tasks.py#143-282) signature with 8 params + sensible defaults for backward compat.
2. Replace lines 222–230 (hardcoded MCP payload) with real user values.
3. Add user financial profile block into the Groq prompt context (income, EMI, EMI-to-income ratio, loan type, etc.)

## Verification Plan

1. `npx tsc --noEmit` — no new TS errors
2. Restart Docker containers, confirm healthy
3. Upload with sample values (age 28, income 45000, EMI 18000, loan 600000, tenure 48, credit 680, Salaried, Car Loan)
4. Risk report should mention EMI-to-income ratio and be personalized
