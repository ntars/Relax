-- 生日表：家庭成员及好友的生日记录。
CREATE TABLE IF NOT EXISTS birthdays (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    date TEXT NOT NULL,  -- YYYY-MM-DD，每年重复使用
    is_family INTEGER DEFAULT 0,  -- 1=家庭成员，0=好友
    created_by TEXT NOT NULL REFERENCES members(id),
    created_at TEXT NOT NULL
);
