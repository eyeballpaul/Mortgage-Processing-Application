using System.ComponentModel.DataAnnotations;
using PD.Mortgages.Domain.Events;
using PD.Mortgages.Domain.Types.Enums;

namespace PD.Mortgages.Domain.Entities;

public sealed class MortgageApplication
{
    private readonly List<MortgageDocument> _documents = [];
    private readonly List<MortgageApplicationAuditEntry> _legacyAuditTrail = [];
    private readonly List<MortgageApplicationAuditEntry> _pendingAuditEntries = [];
    private readonly List<MortgageApplicationEvent> _pendingEvents = [];
    private readonly List<CustomerConsent> _consentHistory = [];
    private readonly List<ApplicationCorrection> _corrections = [];
    private readonly List<FinancialCorrectionReview> _previousFinancialReviews = [];
    private readonly TimeProvider _clock;

    public MortgageApplication() : this(TimeProvider.System) { }

    public MortgageApplication(TimeProvider clock)
    {
        _clock = clock ?? throw new ArgumentNullException(nameof(clock));
        CreatedAtUtc = UpdatedAtUtc = UtcNow;
    }

    private DateTime UtcNow => _clock.GetUtcNow().UtcDateTime;

    public Guid Id { get; private set; } = Guid.NewGuid();
    public long Version { get; private set; }

    /// <summary>The version the aggregate had when it was last loaded from or saved to its repository.</summary>
    public long PersistedVersion { get; private set; }
    public string? OwnerId { get; private set; }
    public string? CreatedByEmployeeId { get; private set; }
    public string? CreatedByEmployeeName { get; private set; }
    public DateTime CreatedAtUtc { get; private set; }
    public DateTime UpdatedAtUtc { get; private set; }
    public ApplicationStatus Status { get; private set; } = ApplicationStatus.InProgress;
    public string? FirstName { get; private set; }
    public string? LastName { get; private set; }
    public string? Email { get; private set; }
    public string? PhoneNumber { get; private set; }
    public decimal? PropertyValue { get; private set; }
    public decimal? Deposit { get; private set; }
    public decimal? AnnualIncome { get; private set; }
    public decimal? MonthlyCommitments { get; private set; }
    public EmploymentType? EmploymentType { get; private set; }
    public bool CreditCheckConsent { get; private set; }
    public bool ConsentsRecorded { get; private set; }
    public DecisionInPrincipleResult? DecisionInPrinciple { get; private set; }
    public string? SelectedProductId { get; private set; }
    public SelectedMortgageProductSnapshot? SelectedProduct { get; private set; }
    public Guid? SubmissionKey { get; private set; }
    public long? SubmissionExpectedVersion { get; private set; }
    public IReadOnlyCollection<MortgageDocument> Documents => _documents.AsReadOnly();
    /// <summary>Audit entries still stored inside older snapshots; repositories move them to the audit store on save.</summary>
    public IReadOnlyCollection<MortgageApplicationAuditEntry> LegacyAuditTrail => _legacyAuditTrail.AsReadOnly();

    /// <summary>Audit entries recorded since the aggregate was last persisted.</summary>
    public IReadOnlyCollection<MortgageApplicationAuditEntry> PendingAuditEntries => _pendingAuditEntries.AsReadOnly();

    /// <summary>Events raised since the aggregate was last persisted.</summary>
    public IReadOnlyCollection<MortgageApplicationEvent> PendingEvents => _pendingEvents.AsReadOnly();
    public IReadOnlyCollection<CustomerConsent> ConsentHistory => _consentHistory.AsReadOnly();
    public IReadOnlyCollection<ApplicationCorrection> Corrections => _corrections.AsReadOnly();
    public bool FinancialReviewRequired { get; private set; }
    public FinancialCorrectionReview? FinancialReview { get; private set; }
    public IReadOnlyCollection<FinancialCorrectionReview> PreviousFinancialReviews => _previousFinancialReviews.AsReadOnly();
    public bool FinancialReviewFollowUpRequired => !FinancialReviewRequired && FinancialReview is { ConfirmedAtUtc: not null } review &&
        (!review.ProductEligible || review.Decision.Outcome != DecisionInPrincipleOutcome.WithinIndicativeRange ||
         review.CurrentProduct != SelectedProduct);

    public void RestoreCorrections(
        IEnumerable<ApplicationCorrection> corrections, bool financialReviewRequired, FinancialCorrectionReview? financialReview,
        IEnumerable<FinancialCorrectionReview> previousFinancialReviews)
    {
        if (_corrections.Count != 0 || _previousFinancialReviews.Count != 0 || FinancialReviewRequired || FinancialReview is not null)
            throw new InvalidOperationException("Correction history has already been restored.");
        _corrections.AddRange(corrections);
        _previousFinancialReviews.AddRange(previousFinancialReviews);
        FinancialReviewRequired = financialReviewRequired;
        FinancialReview = financialReview;
    }

    public void CorrectSubmittedDetails(ApplicationCorrectionValues values, string reason, string staffId, string? staffName)
    {
        EnsureSubmittedForCorrection();
        ArgumentNullException.ThrowIfNull(values);
        if (string.IsNullOrWhiteSpace(reason) || reason.Trim().Length > 500)
            throw new ArgumentException("Enter a reason for the correction, up to 500 characters.", nameof(reason));
        if (string.IsNullOrWhiteSpace(staffId))
            throw new ArgumentException("A staff identity is required.", nameof(staffId));
        ValidateApplicant(values.FirstName, values.LastName, values.Email, values.PhoneNumber);
        if (values.PropertyValue is < 50_000 or > 5_000_000 || values.Deposit < 0 ||
            values.Deposit >= values.PropertyValue || values.AnnualIncome is < 10_000 or > 10_000_000 ||
            values.MonthlyCommitments is < 0 or > 100_000 || !Enum.IsDefined(values.EmploymentType))
            throw new ArgumentException("Enter valid property and financial details.", nameof(values));

        var before = CurrentCorrectionValues();
        var after = values with
        {
            FirstName = values.FirstName.Trim(), LastName = values.LastName.Trim(),
            Email = values.Email.Trim(), PhoneNumber = values.PhoneNumber.Trim()
        };
        if (before == after)
            throw new ArgumentException("Change at least one detail before saving.", nameof(values));
        var financialChange = before.PropertyValue != after.PropertyValue || before.Deposit != after.Deposit ||
            before.AnnualIncome != after.AnnualIncome || before.MonthlyCommitments != after.MonthlyCommitments ||
            before.EmploymentType != after.EmploymentType;
        _corrections.Add(new ApplicationCorrection(Guid.NewGuid(), UtcNow, staffId, staffName,
            reason.Trim(), before, after, financialChange));
        FirstName = after.FirstName;
        LastName = after.LastName;
        Email = after.Email;
        PhoneNumber = after.PhoneNumber;
        PropertyValue = after.PropertyValue;
        Deposit = after.Deposit;
        AnnualIncome = after.AnnualIncome;
        MonthlyCommitments = after.MonthlyCommitments;
        EmploymentType = after.EmploymentType;
        if (financialChange)
        {
            FinancialReviewRequired = true;
            if (FinancialReview is not null) _previousFinancialReviews.Add(FinancialReview);
            FinancialReview = null;
        }
        Version++;
    }

    public void RecordFinancialCorrectionReview(DecisionInPrincipleResult decision, bool productEligible,
        SelectedMortgageProductSnapshot? currentProduct, string staffId, string? staffName)
    {
        EnsureSubmittedForCorrection();
        if (!FinancialReviewRequired || _corrections.LastOrDefault(correction => correction.FinancialDetailsChanged) is not { } correction)
            throw new InvalidOperationException("There is no financial correction requiring review.");
        if (string.IsNullOrWhiteSpace(staffId))
            throw new ArgumentException("A staff identity is required.", nameof(staffId));
        ArgumentNullException.ThrowIfNull(decision);
        var values = CurrentCorrectionValues();
        if (decision.RequestedLoanAmount != values.PropertyValue - values.Deposit ||
            string.IsNullOrWhiteSpace(decision.RuleVersion) || !Enum.IsDefined(decision.Outcome) ||
            (CreditCheckConsent
                ? decision.Outcome == DecisionInPrincipleOutcome.CreditCheckNotSelected || decision.IndicativeMaximumBorrowing is null or < 0
                : decision.Outcome != DecisionInPrincipleOutcome.CreditCheckNotSelected || decision.IndicativeMaximumBorrowing is not null) ||
            productEligible != (currentProduct is not null) ||
            (currentProduct is not null && currentProduct.Id != SelectedProductId))
            throw new ArgumentException("The review does not match the corrected application.", nameof(decision));

        if (FinancialReview is not null) _previousFinancialReviews.Add(FinancialReview);
        FinancialReview = new FinancialCorrectionReview(correction.Id, decision, productEligible, currentProduct,
            UtcNow, staffId, staffName);
        Version++;
    }

    public void ConfirmFinancialCorrectionReview(string staffId, string? staffName)
    {
        EnsureSubmittedForCorrection();
        if (!FinancialReviewRequired || FinancialReview is null || FinancialReview.ConfirmedAtUtc is not null)
            throw new InvalidOperationException("Run the financial review before confirming it.");
        if (string.IsNullOrWhiteSpace(staffId))
            throw new ArgumentException("A staff identity is required.", nameof(staffId));
        FinancialReview = FinancialReview with { ConfirmedAtUtc = UtcNow, ConfirmedBy = staffId, ConfirmedByName = staffName };
        FinancialReviewRequired = false;
        Version++;
    }

    private ApplicationCorrectionValues CurrentCorrectionValues() =>
        FirstName is not null && LastName is not null && Email is not null && PhoneNumber is not null &&
        PropertyValue is { } property && Deposit is { } deposit && AnnualIncome is { } income &&
        MonthlyCommitments is { } commitments && EmploymentType is { } employment
            ? new(FirstName, LastName, Email, PhoneNumber, property, deposit, income, commitments, employment)
            : throw new InvalidOperationException("The submitted application has incomplete details.");

    private void EnsureSubmittedForCorrection()
    {
        if (Status is not (ApplicationStatus.Submitted or ApplicationStatus.AwaitingInformation))
            throw new InvalidOperationException("Only submitted applications awaiting review can be corrected.");
    }

    public static MortgageApplication Rehydrate(
        Guid id,
        long version,
        string? ownerId,
        DateTime createdAtUtc,
        DateTime updatedAtUtc,
        ApplicationStatus status,
        string? firstName,
        string? lastName,
        string? email,
        string? phoneNumber,
        decimal? propertyValue,
        decimal? deposit,
        decimal? annualIncome,
        decimal? monthlyCommitments,
        EmploymentType? employmentType,
        bool creditCheckConsent,
        bool consentsRecorded,
        DecisionInPrincipleResult? decisionInPrinciple,
        string? selectedProductId,
        SelectedMortgageProductSnapshot? selectedProduct,
        IEnumerable<MortgageDocument> documents,
        IEnumerable<MortgageApplicationAuditEntry> auditTrail,
        string? createdByEmployeeId = null,
        IEnumerable<CustomerConsent>? consentHistory = null,
        Guid? submissionKey = null,
        long? submissionExpectedVersion = null,
        TimeProvider? clock = null)
    {
        var application = new MortgageApplication(clock ?? TimeProvider.System)
        {
            Id = id,
            Version = version,
            PersistedVersion = version,
            OwnerId = ownerId,
            CreatedByEmployeeId = createdByEmployeeId,
            CreatedAtUtc = createdAtUtc,
            UpdatedAtUtc = updatedAtUtc,
            Status = status,
            FirstName = firstName,
            LastName = lastName,
            Email = email,
            PhoneNumber = phoneNumber,
            PropertyValue = propertyValue,
            Deposit = deposit,
            AnnualIncome = annualIncome,
            MonthlyCommitments = monthlyCommitments,
            EmploymentType = employmentType,
            CreditCheckConsent = creditCheckConsent,
            ConsentsRecorded = consentsRecorded,
            DecisionInPrinciple = decisionInPrinciple,
            SelectedProductId = selectedProductId,
            SelectedProduct = selectedProduct,
            SubmissionKey = submissionKey,
            SubmissionExpectedVersion = submissionExpectedVersion
        };
        application._documents.AddRange(documents);
        application._legacyAuditTrail.AddRange(auditTrail);
        if (consentHistory is not null)
        {
            application._consentHistory.AddRange(consentHistory);
        }

        return application;
    }

    public static MortgageApplication CreateForEmployee(string employeeId, TimeProvider? clock = null)
    {
        if (string.IsNullOrWhiteSpace(employeeId))
        {
            throw new ArgumentException("An employee identity is required.", nameof(employeeId));
        }

        return new MortgageApplication(clock ?? TimeProvider.System) { CreatedByEmployeeId = employeeId };
    }

    public void RecordCreatorDisplayName(string? name)
    {
        if (name is not null && (string.IsNullOrWhiteSpace(name) || name.Length > 200))
            throw new ArgumentException("The staff display name is invalid.", nameof(name));
        CreatedByEmployeeName = name;
    }

    public void RecordAudit(string actorId, string action, string? actorDisplayName = null)
    {
        if (string.IsNullOrWhiteSpace(actorId) || string.IsNullOrWhiteSpace(action))
        {
            throw new ArgumentException("An audit event requires an actor and action.");
        }

        _pendingAuditEntries.Add(new MortgageApplicationAuditEntry(UtcNow, actorId, action) { ActorDisplayName = actorDisplayName });
    }

    public void ClearLegacyAuditTrail() => _legacyAuditTrail.Clear();

    /// <summary>
    /// Called by a repository after the aggregate, its pending audit entries and its pending events
    /// have been durably stored together.
    /// </summary>
    public void MarkPersisted()
    {
        PersistedVersion = Version;
        _pendingAuditEntries.Clear();
        _pendingEvents.Clear();
    }

    public void AssignOwner(string ownerId)
    {
        if (string.IsNullOrWhiteSpace(ownerId))
        {
            throw new ArgumentException("An application owner is required.", nameof(ownerId));
        }

        if (OwnerId is not null && !string.Equals(OwnerId, ownerId, StringComparison.Ordinal))
        {
            throw new InvalidOperationException("The application already belongs to another owner.");
        }

        OwnerId = ownerId;
    }

    public void TransferOwner(string currentOwnerId, string newOwnerId)
    {
        EnsureEditable();
        if (string.IsNullOrWhiteSpace(currentOwnerId) || string.IsNullOrWhiteSpace(newOwnerId))
            throw new ArgumentException("Both application owners are required.");
        if (!string.Equals(OwnerId, currentOwnerId, StringComparison.Ordinal))
            throw new UnauthorizedAccessException("The application is not available to this owner.");
        if (string.Equals(currentOwnerId, newOwnerId, StringComparison.Ordinal))
            throw new ArgumentException("The new owner must be different.", nameof(newOwnerId));

        OwnerId = newOwnerId;
        Touch();
    }

    public void UpdateApplicant(string firstName, string lastName, string email, string phoneNumber)
    {
        EnsureEditable();
        ValidateApplicant(firstName, lastName, email, phoneNumber);
        FirstName = firstName.Trim();
        LastName = lastName.Trim();
        Email = email.Trim();
        PhoneNumber = phoneNumber.Trim();
        Touch();
    }

    public void UpdateQualification(decimal propertyValue, decimal deposit)
    {
        EnsureEditable();
        if (propertyValue is < 50_000 or > 5_000_000 || deposit < 0 || deposit >= propertyValue)
        {
            throw new ArgumentOutOfRangeException(nameof(propertyValue), "Enter a property value between £50,000 and £5,000,000 and a deposit below the property value.");
        }

        PropertyValue = propertyValue;
        Deposit = deposit;
        DecisionInPrinciple = null;
        SelectedProductId = null;
        SelectedProduct = null;
        Touch();
    }

    public void UpdateFinances(decimal annualIncome, decimal monthlyCommitments, EmploymentType employmentType)
    {
        EnsureEditable();
        if (annualIncome is < 10_000 or > 10_000_000 || monthlyCommitments is < 0 or > 100_000)
        {
            throw new ArgumentOutOfRangeException(nameof(annualIncome), "Enter an annual income between £10,000 and £10,000,000 and monthly commitments between £0 and £100,000.");
        }

        if (!Enum.IsDefined(typeof(EmploymentType), employmentType))
        {
            throw new ArgumentOutOfRangeException(nameof(employmentType), "Select a valid employment type.");
        }

        AnnualIncome = annualIncome;
        MonthlyCommitments = monthlyCommitments;
        EmploymentType = employmentType;
        DecisionInPrinciple = null;
        Touch();
    }

    public void RecordConsents(bool creditCheckConsent, string termsVersion, string actorId)
    {
        EnsureEditable();
        if (string.IsNullOrWhiteSpace(termsVersion) || string.IsNullOrWhiteSpace(actorId))
        {
            throw new ArgumentException("Consent records require a terms version and actor.");
        }

        var recordedAtUtc = UtcNow;
        CreditCheckConsent = creditCheckConsent;
        ConsentsRecorded = true;
        _consentHistory.Add(new CustomerConsent(
            ConsentPurpose.CreditCheck,
            creditCheckConsent,
            termsVersion,
            recordedAtUtc,
            actorId));
        DecisionInPrinciple = null;
        Touch();
    }

    public (decimal PropertyValue, decimal Deposit, decimal AnnualIncome, bool CreditCheckConsent) GetDecisionInputs()
    {
        EnsureEditable();
        if (PropertyValue is null || Deposit is null || AnnualIncome is null)
        {
            throw new InvalidOperationException("Complete your property, deposit and income details before viewing a decision in principle.");
        }

        return (PropertyValue.Value, Deposit.Value, AnnualIncome.Value, CreditCheckConsent);
    }

    public void RecordIndicativeDecision(DecisionInPrincipleResult result)
    {
        var inputs = GetDecisionInputs();
        if (result.RequestedLoanAmount != inputs.PropertyValue - inputs.Deposit ||
            string.IsNullOrWhiteSpace(result.RuleVersion) ||
            !Enum.IsDefined(result.Outcome) ||
            (inputs.CreditCheckConsent
                ? result.Outcome == DecisionInPrincipleOutcome.CreditCheckNotSelected || result.IndicativeMaximumBorrowing is null or < 0
                : result.Outcome != DecisionInPrincipleOutcome.CreditCheckNotSelected || result.IndicativeMaximumBorrowing is not null))
            throw new ArgumentException("The eligibility decision does not match the application.", nameof(result));

        DecisionInPrinciple = result;
        Touch();
    }

    public void SelectProduct(string productId, SelectedMortgageProductSnapshot product)
    {
        EnsureEditable();
        if (string.IsNullOrWhiteSpace(productId))
        {
            throw new ArgumentException("A mortgage product must be selected.", nameof(productId));
        }
        ArgumentNullException.ThrowIfNull(product);
        if (!string.Equals(productId, product.Id, StringComparison.Ordinal))
        {
            throw new ArgumentException("The selected product must match its saved terms.", nameof(product));
        }

        SelectedProductId = productId;
        SelectedProduct = product;
        Touch();
    }

    public void AddDocument(Guid documentId, string fileName, long sizeInBytes)
    {
        EnsureEditable();
        AddDocumentCore(documentId, fileName, sizeInBytes);
    }

    public void AddStaffDocument(Guid documentId, string fileName, long sizeInBytes)
    {
        AddDocumentCore(documentId, fileName, sizeInBytes);
    }

    public void AddSubmittedCustomerDocument(Guid documentId, string fileName, long sizeInBytes)
    {
        if (Status is not (ApplicationStatus.Submitted or ApplicationStatus.AwaitingInformation))
            throw new InvalidOperationException("Documents can be added after submission.");
        AddDocumentCore(documentId, fileName, sizeInBytes);
    }

    private void AddDocumentCore(Guid documentId, string fileName, long sizeInBytes)
    {
        if (documentId == Guid.Empty || string.IsNullOrWhiteSpace(fileName) || sizeInBytes <= 0)
        {
            throw new ArgumentException("A document must have an identifier, file name and positive size.");
        }

        _documents.Add(new MortgageDocument(documentId, fileName, sizeInBytes, UtcNow));
        TouchDocument();
    }

    public void SetDocumentReview(Guid documentId, MortgageDocumentType type, IReadOnlyDictionary<string, string> values)
    {
        if (!Enum.IsDefined(type))
            throw new ArgumentOutOfRangeException(nameof(type));
        ArgumentNullException.ThrowIfNull(values);
        if (values.Count > 10 || values.Any(value =>
            string.IsNullOrWhiteSpace(value.Key) || value.Key.Length > 80 ||
            string.IsNullOrWhiteSpace(value.Value) || value.Value.Length > 500))
            throw new ArgumentException("Document review values are invalid.", nameof(values));

        var index = _documents.FindIndex(document => document.Id == documentId);
        if (index < 0)
            throw new KeyNotFoundException("The document was not found.");
        _documents[index] = _documents[index] with
        {
            Review = new MortgageDocumentReview(type, new Dictionary<string, string>(values), null, null)
        };
        TouchDocument();
    }

    public void SetDocumentVerification(Guid documentId, bool verified, string actorId)
    {
        if (string.IsNullOrWhiteSpace(actorId))
            throw new ArgumentException("A staff identity is required.", nameof(actorId));
        var index = _documents.FindIndex(document => document.Id == documentId);
        if (index < 0)
            throw new KeyNotFoundException("The document was not found.");
        var review = _documents[index].Review
            ?? throw new InvalidOperationException("Review the document before verifying it.");
        if (verified && review.Type == MortgageDocumentType.Unclassified)
            throw new InvalidOperationException("Choose a document type before verifying it.");
        _documents[index] = _documents[index] with
        {
            Review = review with { VerifiedBy = verified ? actorId : null, VerifiedAtUtc = verified ? UtcNow : null, VerifiedByName = null }
        };
        TouchDocument();
    }

    public void SetDocumentVerification(Guid documentId, bool verified, string actorId, string? displayName)
    {
        SetDocumentVerification(documentId, verified, actorId);
        var index = _documents.FindIndex(document => document.Id == documentId);
        _documents[index] = _documents[index] with
        {
            Review = _documents[index].Review! with { VerifiedByName = verified ? displayName : null }
        };
    }

    public void SetDocumentAnalysis(Guid documentId, MortgageDocumentType type, IReadOnlyDictionary<string, string> values,
        string classifierId, double confidence)
    {
        if (string.IsNullOrWhiteSpace(classifierId) || classifierId.Length > 64 ||
            !double.IsFinite(confidence) || confidence is < 0 or > 1)
            throw new ArgumentException("Document analysis metadata is invalid.");
        SetDocumentReview(documentId, type, values);
        var index = _documents.FindIndex(document => document.Id == documentId);
        _documents[index] = _documents[index] with
        {
            Review = _documents[index].Review! with
            {
                Analysis = new MortgageDocumentAnalysis(classifierId, confidence, _clock.GetUtcNow())
            }
        };
    }

    private void TouchDocument()
    {
        // SubmittedAt is derived from UpdatedAtUtc for customer receipt recovery.
        if (Status == ApplicationStatus.InProgress)
            Touch();
        else
            Version++;
    }

    public void Submit(Guid? submissionKey = null)
    {
        EnsureEditable();
        if (submissionKey == Guid.Empty)
        {
            throw new ArgumentException("A valid submission key is required.", nameof(submissionKey));
        }
        if (string.IsNullOrWhiteSpace(FirstName) ||
            string.IsNullOrWhiteSpace(LastName) ||
            string.IsNullOrWhiteSpace(Email) ||
            string.IsNullOrWhiteSpace(PhoneNumber) ||
            PropertyValue is null ||
            Deposit is null ||
            AnnualIncome is null ||
            EmploymentType is null ||
            !ConsentsRecorded ||
            DecisionInPrinciple is null ||
            SelectedProductId is null)
        {
            throw new InvalidOperationException("Complete your applicant, property, income and product details before submitting.");
        }
        if (SelectedProduct is null || !string.Equals(SelectedProductId, SelectedProduct.Id, StringComparison.Ordinal))
        {
            throw new InvalidOperationException("Select the product again to record its terms before submitting.");
        }

        ValidateApplicant(FirstName, LastName, Email, PhoneNumber);
        if (PropertyValue is < 50_000 or > 5_000_000 || Deposit < 0 || Deposit >= PropertyValue ||
            AnnualIncome is < 10_000 or > 10_000_000 || MonthlyCommitments is null or < 0 or > 100_000 ||
            !Enum.IsDefined(EmploymentType.Value))
        {
            throw new InvalidOperationException("Review your property and income details before submitting.");
        }

        SubmissionExpectedVersion = submissionKey is null ? null : Version;
        SubmissionKey = submissionKey;
        Status = ApplicationStatus.Submitted;
        Touch();
        _pendingEvents.Add(new ApplicationSubmitted(Id, UpdatedAtUtc));
    }

    private static void ValidateApplicant(string? firstName, string? lastName, string? email, string? phoneNumber)
    {
        if (string.IsNullOrWhiteSpace(firstName) || firstName.Trim().Length is < 2 or > 60 ||
            string.IsNullOrWhiteSpace(lastName) || lastName.Trim().Length is < 2 or > 60 ||
            string.IsNullOrWhiteSpace(email) || email.Trim().Length > 254 ||
            !new EmailAddressAttribute().IsValid(email.Trim()) ||
            string.IsNullOrWhiteSpace(phoneNumber) || phoneNumber.Trim().Length > 30 ||
            !new PhoneAttribute().IsValid(phoneNumber.Trim()))
        {
            throw new ArgumentException("Enter a valid name, email address and phone number.");
        }
    }

    private void EnsureEditable()
    {
        if (Status != ApplicationStatus.InProgress)
        {
            throw new InvalidOperationException("Submitted applications cannot be changed.");
        }
    }

    private void Touch()
    {
        UpdatedAtUtc = UtcNow;
        Version++;
    }
}
