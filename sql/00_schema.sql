-- =====================================================================
-- Lakeshore Audience Panel (fictional) -- schema
-- Engine: SQLite 3.25+ (window functions). All data is SYNTHETIC.
-- =====================================================================
-- A media-measurement panel recruits households that report their
-- TV / radio / streaming use every week. Panelists earn incentives and
-- can drop out at any time. Keeping good panelists is expensive to get
-- wrong: every dropout must be replaced by a new, costly recruit.
-- =====================================================================

DROP TABLE IF EXISTS support_contacts;
DROP TABLE IF EXISTS incentive_payments;
DROP TABLE IF EXISTS weekly_reports;
DROP TABLE IF EXISTS panelists;
DROP TABLE IF EXISTS regions;

-- Lookup: where the panelist lives
CREATE TABLE regions (
    region_id     INTEGER PRIMARY KEY,
    region_name   TEXT    NOT NULL,
    province      TEXT    NOT NULL
);

-- One row per recruited panelist (household)
CREATE TABLE panelists (
    panelist_id          INTEGER PRIMARY KEY,
    recruit_date         DATE    NOT NULL,           -- always a Monday
    region_id            INTEGER NOT NULL REFERENCES regions(region_id),
    age_band             TEXT    NOT NULL,           -- head of household
    household_size       INTEGER NOT NULL,
    recruitment_channel  TEXT    NOT NULL,           -- Phone / Mail / Online / Referral
    device_type          TEXT    NOT NULL,           -- Meter / App / Diary
    exit_date            DATE,                       -- NULL = still active at data cut-off
    exit_reason          TEXT
);

-- One row per panelist per expected reporting week while enrolled
CREATE TABLE weekly_reports (
    panelist_id     INTEGER NOT NULL REFERENCES panelists(panelist_id),
    week_start      DATE    NOT NULL,                -- Monday of the week
    week_number     INTEGER NOT NULL,                -- 1 = first week after recruitment
    reported        INTEGER NOT NULL CHECK (reported IN (0, 1)),
    minutes_logged  INTEGER NOT NULL,
    PRIMARY KEY (panelist_id, week_start)
);

-- Every incentive paid out
CREATE TABLE incentive_payments (
    payment_id      INTEGER PRIMARY KEY,
    panelist_id     INTEGER NOT NULL REFERENCES panelists(panelist_id),
    payment_date    DATE    NOT NULL,
    incentive_type  TEXT    NOT NULL,                -- Monthly / Loyalty Bonus / Reactivation
    amount_cad      REAL    NOT NULL
);

-- Inbound contacts to the panel support desk
CREATE TABLE support_contacts (
    contact_id      INTEGER PRIMARY KEY,
    panelist_id     INTEGER NOT NULL REFERENCES panelists(panelist_id),
    contact_date    DATE    NOT NULL,
    reason          TEXT    NOT NULL
);

CREATE INDEX ix_reports_week     ON weekly_reports (week_start);
CREATE INDEX ix_payments_member  ON incentive_payments (panelist_id, payment_date);
CREATE INDEX ix_contacts_member  ON support_contacts (panelist_id, contact_date);
CREATE INDEX ix_panelists_recruit ON panelists (recruit_date);
