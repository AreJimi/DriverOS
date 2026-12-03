---
description: Build and evolve the DriverOS AI platform across its Django
  backend, public marketing landing page, and Flutter driver
  application. Use when implementing DriverOS features, data workflows,
  AI-assisted driver intelligence, incentives, churn/reactivation, or
  the associated user experiences.
name: driveros-platform
---

# DriverOS AI --- Platform Development Skill

## 1. Mission

Build **DriverOS AI**, an AI-powered driver intelligence and growth
platform for Snapp. The platform should create a trustworthy,
continuously updated view of each driver's partnership, activity,
earnings, operating costs, needs, and journey. It should turn that view
into useful daily actions, relevant incentives, support interventions,
and longer-term growth plans.

The product addresses a gap in generic, predefined CRM campaigns: driver
needs and behavior change over time, while existing systems may not
connect activity, income opportunities, support history, and partnership
context.

Deliver and maintain three coordinated product surfaces:

1.  **Django backend** --- source of truth for driver, trip, earnings,
    needs, incentive, and intelligence data; APIs; business rules;
    integrations; operational administration.
2.  **Marketing landing page** --- public explanation of DriverOS AI,
    its value, capabilities, and a clear demo/contact conversion path.
3.  **Flutter mobile application** --- driver-facing experience for
    personalized actions, earnings insights, relevant offers, progress,
    notifications, and support.

Keep the three surfaces consistent in terminology, permissions, data
definitions, and product behavior.

## 2. Working rules

### 2.1 Inspect before changing

Before implementation:

-   Inspect the repository, directory structure, existing applications,
    framework versions, package manifests, environment configuration,
    tests, and coding conventions.
-   Identify which backend, landing-page, and Flutter projects already
    exist.
-   Reuse existing architecture and components wherever practical.
-   Check whether a requested feature already exists before adding a new
    model, endpoint, screen, or dependency.
-   Report missing prerequisites clearly. Do not silently replace the
    existing stack or restructure the repository.

### 2.2 Do not generate scaffold or disposable files

**Do not run project-scaffolding commands** such as:

-   `flutter create .`
-   `django-admin startproject ...`
-   `python manage.py startapp ...`
-   `npm create ...`, `npx create-next-app ...`, or equivalent
    generators

Do not manually create boilerplate that a framework or package manager
owns, including generated platform scaffolding, dependency lockfiles,
build output, compiled assets, caches, or tool metadata. Do not
overwrite or delete existing generated files without a specific reason.

Create or edit only the application-owned source, configuration, tests,
documentation, and other files needed for the requested feature. If a
required project scaffold does not exist, explain the prerequisite and
ask before generating it.

For Django schema changes, create proper version-controlled migration
files using Django's migration tooling after model changes; do not
handwrite migration files. Do not run destructive migrations or reset
data without explicit approval.

### 2.3 Engineering principles

-   Prefer small, reviewable, incremental changes over broad rewrites.
-   Follow the repository's established naming, formatting, linting, and
    testing conventions.
-   Keep business rules in the backend; clients must not independently
    calculate authoritative eligibility, churn state, or payouts.
-   Use typed contracts and explicit validation at system boundaries.
-   Make data provenance, freshness, and confidence visible wherever
    they affect decisions.
-   Design for missing, delayed, duplicated, and conflicting source
    data.
-   Never fabricate driver records, operational metrics, model
    performance, partner offers, testimonials, or business outcomes.
-   Use synthetic fixtures only in tests and label them clearly.
-   Add dependencies only when the existing stack cannot reasonably meet
    the requirement.

## 3. Product scope and domain requirements

### 3.1 Driver profile and partnership tenure

Maintain a canonical driver profile with, at minimum:

-   Stable internal driver identifier and source-system identifiers.
-   City/operating area and relevant service region.
-   Activation date and current account status.
-   Partnership history, including start/end dates, status changes, and
    relevant milestones.
-   Preferred locale, time zone, and notification preferences where
    available and consented to.

Keep account status distinct from activity status. A driver may have an
active account but no recent trips.

### 3.2 Driver activity and trip history

Support:

-   Completed trips and other trip states where supplied by source
    systems.
-   Active days, based on a documented definition of a day with at least
    one qualifying completed trip.
-   Last completed trip date.
-   Days since last completed trip.
-   Trip frequency and trends over configurable reporting windows.
-   Online hours and distance, when source data supports them.

Use completed trips for inactivity and churn calculations unless product
policy explicitly defines another qualifying event. Treat drivers with
no completed trips as a distinct case; do not calculate a misleading
number of days from a null last-trip date.

### 3.3 Behavioral segments

Support the following business-facing segments:

-   Full-time
-   Part-time
-   Newly active
-   Irregular

Segment rules must be configurable and versioned. Do not hard-code
arbitrary trip counts or hours as universal definitions. A segment
assignment should record:

-   Segment name and rule/version.
-   Effective date and evaluation date.
-   Evidence/metrics used.
-   Confidence or rule outcome where relevant.

Allow the backend to represent overlapping analytical attributes if
useful, while presenting the agreed primary segment consistently in
product experiences.

### 3.4 Churn and reactivation

Track a lifecycle that can represent:

-   Healthy/regular activity.
-   Declining activity.
-   Approaching the 14-day inactivity threshold.
-   Churned.
-   Reactivated.

Use **14 days without a completed trip as the default churn threshold**,
with the threshold configurable by market or business policy. The
approaching-churn warning should be configurable and should occur before
the threshold. Detect declining activity using explainable comparisons
against the driver's own baseline and an agreed observation window.

Record signal timestamps, evidence, rule/model version, and subsequent
outcomes. A reactivation event must link to the preceding
inactivity/churn episode when possible and record the known trigger or
intervention without presenting an unverified hypothesis as fact.

### 3.5 Earnings and operating costs

Where source data is available, track:

-   Gross fares.
-   Platform commissions and other deductions.
-   Bonuses and incentive earnings.
-   Online hours and distance.
-   Fuel and maintenance costs, with source and estimation method.
-   Driver net earnings or estimated operating income.

Keep actual, estimated, and unavailable values distinct. Document
formulas and currency. Never imply that estimated fuel or maintenance
costs are verified actual expenses.

A useful initial calculation is:

`estimated_driver_net = gross_fares - commissions - other_deductions + bonuses - fuel_cost - maintenance_cost`

Only calculate this when the required components are available. Show the
reporting period, currency, and whether the result is actual or
estimated.

### 3.6 Incentive catalog, eligibility, and economics

Support an incentive catalog with:

-   Offer type and description.
-   Qualifying criteria and exclusions.
-   Target and measurement window.
-   Start date, deadline, and expiry behavior.
-   Payout rules, caps, and currency.
-   Eligibility rule/version.
-   Funding source and estimated/actual cost to Snapp.
-   Market, segment, and campaign applicability.
-   Status, approval history, and audit trail.

Eligibility must be evaluated server-side and be reproducible for a
given rule version and input snapshot. Prevent duplicate or conflicting
offers where campaign policy disallows them. Enforce budgets, caps,
deadlines, and payout idempotency.

Distinguish driver reward value from cost to Snapp. Show whether a cost
is forecast, accrued, or paid.

### 3.7 Incentive exposure and response

Track the offer lifecycle with timestamps and source:

-   Created/assigned.
-   Sent or received.
-   Viewed.
-   Accepted, where acceptance is required.
-   Progress updated.
-   Target completed or missed.
-   Approved for payout.
-   Paid, failed, cancelled, or expired.

Do not infer that an offer was viewed merely because it was delivered.
Store events append-only where practical and protect against duplicate
event ingestion. Provide funnel reporting by offer, segment, city, and
period.

### 3.8 Driver needs, support, and journeys

Represent driver needs and pain points, including:

-   Fuel and vehicle wear.
-   Low fares and earnings pressure.
-   Scheduling and working-pattern constraints.
-   Unresolved support issues.
-   Incentive preferences and barriers.
-   Other validated needs discovered through approved sources.

Capture the source, observation date, status, confidence, and whether
the item is driver-reported, system-observed, or an analytical
hypothesis.

Support history should include contact reason, case status,
repeat-contact indicators, resolution, resolution time, and outcome
where permitted. Do not expose internal support notes or sensitive case
details to other drivers or unauthorized roles.

Model journeys by segment using evidence-based patterns: normal work
patterns, early disengagement signals, turning points, and intervention
opportunities. Store reported churn reasons separately from inferred
reasons. Use anonymized examples and quotes only when approved for the
intended use; remove identifying details.

### 3.9 Data coverage and quality

For every imported or derived dataset, retain:

-   Source/system and import or sync batch.
-   Data owner or integration identifier where known.
-   Covered date range and ingestion timestamp.
-   Expected and received record counts where available.
-   Missing-field and validation summaries.
-   Duplicate, stale, rejected, and corrected record counts.
-   Coverage by city and driver segment.

Expose data quality in operational views and APIs. A missing value is
not zero. Downstream AI and incentive decisions must account for
freshness and completeness.

## 4. Default technical architecture

Follow the existing repository if it already establishes a sound
architecture. If the project is greenfield but the user has approved
creation of the required application-owned code, use these defaults:

### Backend

-   Python and Django.
-   Django REST Framework for versioned APIs.
-   PostgreSQL as the relational source of truth.
-   Redis and Celery for asynchronous imports, scheduled evaluations,
    notifications, and non-blocking AI tasks, if required by scale and
    deployment.
-   OpenAPI schema generation using the repository's existing approach.
-   Django Admin for controlled internal operations where suitable.

Keep domain logic in service/domain modules rather than large views or
serializers. Use database transactions for state changes that must be
atomic.

### Landing page

-   Reuse the existing web framework and design system.
-   If none exists, use a modern responsive web stack already approved
    by the project; do not bootstrap a new framework without approval.
-   Keep the landing page fast, accessible, search-engine friendly, and
    responsive.
-   Do not expose private APIs, credentials, internal driver data, or
    operational dashboards publicly.

### Flutter application

-   Reuse the existing Flutter project, routing, state-management,
    networking, theme, and localization conventions.
-   If no convention exists, select a maintainable approach and document
    the choice before introducing broad dependencies.
-   Use typed API models, centralized API/error handling, secure token
    storage, and clear loading/empty/error states.
-   Do not put business-critical rules, secrets, or payout authority in
    the mobile client.

### Integration boundaries

Use adapters for external systems such as trip/activity sources,
earnings, support/CRM, messaging, partner catalogs, and payment
providers. The platform must not assume a source exists until its
contract and access are confirmed.

For each integration, define authentication, pagination, rate limits,
retry behavior, idempotency, field mapping, time zone, currency, and
failure handling. Use environment variables or the approved secrets
manager; never commit secrets.

## 5. Backend implementation requirements

### 5.1 Suggested domain entities

Adapt to existing models and naming. Avoid duplicating data that should
remain in a source system.

-   `Driver`
-   `DriverPartnership` or `PartnershipEvent`
-   `Trip` or `DriverTrip`
-   `DriverActivityDaily`
-   `EarningsRecord` / `EarningsLedgerEntry`
-   `OperatingCost`
-   `DriverSegmentAssignment`
-   `ChurnSignal` and `DriverLifecycleEvent`
-   `Incentive`
-   `IncentiveEligibility` or eligibility evaluation record
-   `DriverOffer` / `IncentiveExposure`
-   `IncentiveProgress`
-   `IncentivePayout`
-   `DriverNeed`
-   `SupportCaseReference` and `SupportOutcome`
-   `ReactivationEvent`
-   `DataSource`, `ImportBatch`, and `DataQualityIssue`
-   `AIRecommendation` / `RecommendationFeedback`
-   `AuditEvent`

Use explicit foreign keys, unique constraints, indexes, decimal fields
for money, and timezone-aware timestamps. Define retention and deletion
behavior for personal data. Use immutable ledger/event records for
financial and exposure history where practical.

### 5.2 API surface

Implement versioned, permission-protected endpoints aligned with the
existing API style. The following is a capability checklist, not a
requirement to create every endpoint as a separate route:

-   Driver profile, partnership history, and account state.
-   Driver activity summaries, trip history, and date-filtered metrics.
-   Segment assignments and lifecycle/churn status.
-   Earnings and operating-cost summaries with period and data-quality
    metadata.
-   Incentive catalog, driver-specific eligible offers, offer detail,
    and progress.
-   Offer exposure events and payout status.
-   Driver needs, support status, and reactivation history.
-   Personalized daily actions and long-term growth plans.
-   Internal data coverage, import status, and quality reports.
-   Internal incentive management, eligibility evaluation, campaign
    performance, and audit history.

Apply pagination, filtering, sorting, validation, stable error formats,
and API versioning. Never allow a client to submit an arbitrary driver
ID and thereby read another driver's private data. Derive driver
identity from authenticated claims for driver-facing endpoints.

### 5.3 Authorization and audit

Use role-based permissions at minimum for:

-   Driver.
-   Support agent.
-   Operations/campaign manager.
-   Analyst.
-   Administrator/service account.

Enforce object-level access in every relevant query and mutation. Log
sensitive reads and all material changes to eligibility rules, offers,
payouts, lifecycle overrides, and user permissions. Separate
driver-facing responses from internal analytical fields.

### 5.4 Background processing

Use asynchronous jobs for source imports, deduplication, daily activity
aggregation, segment assignment, churn evaluation, incentive
eligibility, notification dispatch, and AI recommendation generation.

Jobs must be retry-safe and idempotent. Record job status, last
successful run, failure reason, and affected date range. Provide a safe
way to reprocess a date range without duplicating trips, exposure
events, or payouts.

## 6. AI and decision-support requirements

AI should make driver intelligence more useful, not obscure the evidence
behind a decision.

### 6.1 Recommendation types

Generate or serve:

-   Personalized daily actions.
-   Longer-term driver growth plans.
-   Churn-risk and declining-activity signals.
-   Driver-needs summaries.
-   Relevant incentive suggestions.
-   Relevant Snapp venture or partner matches.
-   Support intervention suggestions and reactivation opportunities.

### 6.2 Evidence and explainability

Every recommendation should include:

-   Recommendation type and concise action.
-   Evidence used and relevant time window.
-   Data freshness and completeness.
-   Confidence or uncertainty, when available.
-   Model/rule version.
-   Creation and expiry timestamps.
-   Expected benefit and potential cost, if estimable.
-   Status: proposed, approved, delivered, dismissed, completed, or
    expired.

Separate facts, driver-reported information, and model-generated
hypotheses. Never present a correlation or prediction as a confirmed
reason for a driver's behavior.

### 6.3 Safety and human oversight

-   Do not make punitive account, access, or earnings decisions solely
    from an AI score.
-   Require configured human approval for campaign launches, material
    eligibility-rule changes, and payout exceptions.
-   Do not send an offer or contact a driver unless eligibility,
    consent, frequency limits, and campaign policy permit it.
-   Provide a way to correct inaccurate profile or need information and
    to dismiss irrelevant recommendations.
-   Minimize personal data sent to model providers. Do not send secrets,
    direct identifiers, or raw support notes unless explicitly approved
    and protected.
-   If no validated model or sufficient labeled data exists, implement
    transparent rules and a clear model interface rather than inventing
    prediction accuracy.

## 7. Marketing landing page requirements

Build a polished, responsive public landing page that explains the
product without exposing internal data.

### Required content

1.  **Hero:** DriverOS AI name, concise value proposition, and primary
    demo/contact CTA.
2.  **Problem:** Generic campaigns do not reflect changing driver needs,
    activity, and income opportunities.
3.  **Solution:** A dynamic driver profile connecting activity,
    earnings, needs, partnership history, and journeys.
4.  **Core capabilities:** Driver intelligence, behavioral segments,
    churn/reactivation, personalized actions, incentive matching, and
    partner opportunities.
5.  **How it works:** Connect data → understand drivers → identify
    opportunities → recommend/measure interventions.
6.  **Benefits:** Explain intended benefits for drivers and operations
    without unsupported numerical claims.
7.  **Privacy and trust:** Explain data protection and responsible AI at
    an approved, non-technical level.
8.  **CTA/contact:** Demo request or contact form with validation,
    accessible success/error states, and spam protection appropriate to
    the existing stack.

Use only approved brand assets, colors, logos, and claims. If brand
guidance is unavailable, use a clean, restrained visual system and keep
assets easy to replace. Do not invent customer logos, testimonials, case
studies, ROI statistics, or live metrics. Use clearly marked
placeholders until verified content is provided.

### Landing page quality

-   Responsive across mobile, tablet, and desktop.
-   Semantic HTML, keyboard accessibility, visible focus, and adequate
    contrast.
-   Optimized images, metadata, social sharing metadata, and sensible
    page performance.
-   Analytics only through approved consent and privacy practices.
-   Form submissions must be validated and handled securely; never
    expose credentials in client code.

## 8. Flutter driver application requirements

The mobile app is primarily a driver-facing product. Keep language
clear, practical, and respectful. Avoid presenting a driver as a risk
score.

### Main experiences

1.  **Home / daily overview**
    -   Greeting and relevant account/partnership status.
    -   Recent activity and last-trip context where useful.
    -   A small prioritized set of daily actions.
    -   Clear indication when information is delayed or unavailable.
2.  **Driver profile**
    -   City, activation/tenure information, and appropriate partnership
        milestones.
    -   Editable preferences and notification controls.
    -   A clear route to correct profile information.
3.  **Activity and earnings**
    -   Trip/activity summaries by period.
    -   Gross fares, commissions, bonuses, and estimated costs with
        clear labels.
    -   Currency, reporting period, and last-updated timestamp.
    -   Empty states where a source or field is unavailable.
4.  **Incentives**
    -   Available and eligible offers.
    -   Qualification criteria, target, deadline, and payout rules.
    -   Progress and offer lifecycle status.
    -   Clear reasons when an offer is no longer available, where policy
        allows.
5.  **Personalized growth actions**
    -   Daily suggestions and longer-term plans.
    -   Short explanations of why an action is suggested.
    -   Dismiss/feedback controls where appropriate.
    -   No guaranteed earnings claims.
6.  **Needs and support**
    -   Approved support entry points and case status.
    -   Ability to communicate or update relevant needs where supported.
    -   Clear distinction between submitted, acknowledged, and resolved
        requests.
7.  **Notifications**
    -   Relevant incentive, progress, support, and reactivation
        messages.
    -   Respect consent, quiet hours, frequency caps, and platform
        permissions.
    -   Deep links must validate authorization and handle expired
        content.

### Mobile quality

-   Support loading, empty, offline, stale-data, permission-denied, and
    recoverable-error states.
-   Use secure authentication and token refresh consistent with backend
    policy.
-   Do not persist sensitive data unnecessarily; protect cached data and
    clear it on logout as appropriate.
-   Respect localization, RTL where required, currency formatting, and
    local date/time.
-   Provide accessible labels, scalable text, sufficient touch targets,
    and screen-reader support.
-   Use push notifications only through an approved provider and consent
    flow.
-   Never treat client-side offer progress or a locally calculated
    payout as authoritative.

## 9. Shared metrics and definitions

Create one authoritative backend definition for each metric and reuse it
across APIs, landing-page claims, and the app.

At minimum define:

-   `completed_trips`: count of qualifying completed trips in the
    selected period.
-   `active_days`: distinct local calendar days containing at least one
    qualifying completed trip.
-   `last_trip_date`: latest qualifying completed-trip timestamp,
    displayed in the driver's relevant time zone.
-   `days_since_last_trip`: local date difference from `last_trip_date`;
    null when no qualifying trip exists.
-   `online_hours`: sum of valid online intervals, with overlap and
    time-zone rules documented.
-   `distance`: source-defined distance with unit and data provenance.
-   `gross_fares`, `commissions`, `bonuses`, and `operating_costs`:
    period-scoped monetary totals with currency.
-   `estimated_driver_net`: calculated only when required inputs are
    sufficiently complete.
-   `offer_view_rate`, `acceptance_rate`, `completion_rate`, and
    `payout_rate`: use explicitly documented denominators and cohort
    windows.
-   `cost_to_snapp`: distinguish forecast, accrued, and actual paid
    incentive cost.
-   `data_coverage`: completeness by source, field, period, city, and
    driver segment.

Use consistent boundary rules for reporting windows. Avoid mixing UTC
dates with local activity days. Define treatment of cancelled trips,
reversals, refunds, duplicate records, and late-arriving events.

## 10. Security, privacy, and compliance

-   Apply least-privilege access and object-level authorization.
-   Use HTTPS in deployed environments and secure session/token
    handling.
-   Validate and normalize all external inputs.
-   Protect against common web/API vulnerabilities, including injection,
    broken access control, CSRF where applicable, and abuse of public
    forms.
-   Rate-limit authentication, public forms, and sensitive endpoints.
-   Keep secrets out of source control, logs, analytics, and client
    bundles.
-   Minimize collected personal data and define retention/deletion
    policies.
-   Restrict access to support records, raw source payloads, and
    internal model features.
-   Provide audit trails for sensitive operations.
-   Follow applicable privacy, consent, and data-protection requirements
    for each operating market. Obtain legal/security review for
    production data processing and AI use.

## 11. Testing and quality gates

Add tests with each feature. Do not treat a successful build as proof of
correct business behavior.

### Backend tests

-   Model constraints, relationships, and migrations.
-   Metric calculations, time zones, null/missing values, and reporting
    boundaries.
-   Segment rules and rule versioning.
-   Churn warning, 14-day threshold, and reactivation transitions.
-   Incentive eligibility, caps, deadlines, duplicate events, and payout
    idempotency.
-   Driver-versus-staff authorization and cross-driver access
    prevention.
-   Import retries, deduplication, partial failures, and data-quality
    reporting.
-   API validation, pagination, and stable error responses.

### Landing page tests

-   Responsive layout and navigation.
-   Form validation, submission, success, and failure states.
-   Accessibility checks and metadata.
-   No unapproved claims or private data exposure.

### Flutter tests

-   Unit tests for parsing, state, and presentation logic.
-   Widget tests for primary screens and all important UI states.
-   Authentication, authorization, refresh, and logout flows.
-   Offer detail, progress, expiry, and deep-link handling.
-   Offline/stale data and API failure behavior.
-   Accessibility and localization checks.

### Quality gates

Run the repository's existing formatter, linter, static analysis, unit
tests, and relevant integration/build checks. Report commands run and
their outcomes. Do not claim tests passed if they were not run. Do not
hide failing tests or weaken assertions merely to obtain a green build.

## 12. Implementation sequence

Work in small, demonstrable increments:

1.  **Repository assessment:** map existing projects, conventions,
    dependencies, and gaps. Summarize the proposed change plan.
2.  **Domain and contracts:** agree data definitions, source contracts,
    permissions, and API schemas before building dependent screens.
3.  **Backend foundation:** implement core models, constraints,
    migrations, services, permissions, and tests.
4.  **Data ingestion and quality:** implement adapters, import tracking,
    deduplication, aggregation, and coverage reporting.
5.  **Driver intelligence:** implement segments, lifecycle/churn rules,
    needs, and explainable recommendations.
6.  **Incentives:** implement catalog, eligibility, exposure events,
    progress, economics, and payout safeguards.
7.  **Flutter experiences:** integrate authenticated APIs and deliver
    driver-facing journeys with complete UI states.
8.  **Landing page:** deliver approved product messaging, responsive
    design, and secure demo/contact conversion.
9.  **Integration and hardening:** run end-to-end checks, security
    review, performance checks, and operational readiness review.

Adjust the order to fit existing dependencies, but do not build client
experiences against unstable or invented API contracts.

## 13. Definition of done

A feature is complete only when:

-   It satisfies the requested behavior and acceptance criteria.
-   Backend validation and authorization enforce the business rule.
-   Data source, freshness, missing-value, and calculation behavior are
    defined.
-   Relevant API contracts and client integrations are updated.
-   Loading, empty, error, stale, and permission states are handled.
-   Automated tests cover important success and failure paths.
-   Accessibility, privacy, and security implications are addressed.
-   Documentation and configuration examples are updated without
    including secrets.
-   No unnecessary scaffold, generated, cache, or build files have been
    added.
-   The implementation summary lists changed files, important design
    decisions, tests run, known limitations, and any external
    credentials/data contracts still required.

## 14. Expected behavior from the development agent

When asked to implement a DriverOS feature:

1.  Restate the intended outcome briefly and identify dependencies.
2.  Inspect the relevant existing code before editing.
3.  Identify the source of truth and the affected
    backend/API/landing/mobile surfaces.
4.  Implement the smallest coherent end-to-end change.
5.  Add or update tests and documentation.
6.  Run appropriate checks and report exact results.
7.  Call out assumptions, unavailable source data, unresolved product
    decisions, and deployment steps.
8.  Do not invent credentials, source integrations, production data,
    model accuracy, partner availability, or business approval.

When a requirement is ambiguous, choose a safe, reversible default only
if it does not affect money, eligibility, privacy, or access. Otherwise,
ask for clarification before implementing that decision.
