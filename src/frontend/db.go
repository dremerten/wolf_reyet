package main

import (
	"database/sql"
	"time"

	_ "modernc.org/sqlite"
)

type userProfile struct {
	UserID, Email, Name, StreetAddress, City, State, ZipCode, Country string
	CcNumber, CcMonth, CcYear                                          string
}

type savedOrderItem struct {
	ProductID      string `json:"product_id"`
	ProductName    string `json:"product_name"`
	Quantity       int32  `json:"quantity"`
	UnitUnits      int64  `json:"unit_units"`
	UnitNanos      int32  `json:"unit_nanos"`
	Currency       string `json:"currency"`
	LineUnits      int64  `json:"line_units"`
	LineNanos      int32  `json:"line_nanos"`
}

type userOrder struct {
	OrderID           string
	PlacedAt          time.Time
	TotalCostUnits    int64
	TotalCostNanos    int32
	TotalCostCurrency string
	ItemsJSON         string
	Items             []savedOrderItem
}

func initDB(path string) (*sql.DB, error) {
	db, err := sql.Open("sqlite", path)
	if err != nil {
		return nil, err
	}
	_, err = db.Exec(`
CREATE TABLE IF NOT EXISTS user_profiles (
  user_id TEXT PRIMARY KEY,
  email TEXT,
  name TEXT,
  street_address TEXT,
  city TEXT,
  state TEXT,
  zip_code TEXT,
  country TEXT,
  cc_number TEXT,
  cc_month TEXT,
  cc_year TEXT,
  updated_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS user_orders (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  order_id TEXT NOT NULL,
  placed_at DATETIME DEFAULT CURRENT_TIMESTAMP,
  total_cost_units INTEGER,
  total_cost_nanos INTEGER,
  total_cost_currency TEXT,
  items_json TEXT
);
`)
	if err != nil {
		return nil, err
	}
	return db, nil
}

func getProfile(db *sql.DB, userID string) (*userProfile, error) {
	row := db.QueryRow(`SELECT user_id, email, name, street_address, city, state, zip_code, country, cc_number, cc_month, cc_year FROM user_profiles WHERE user_id = ?`, userID)
	var p userProfile
	err := row.Scan(&p.UserID, &p.Email, &p.Name, &p.StreetAddress, &p.City, &p.State, &p.ZipCode, &p.Country, &p.CcNumber, &p.CcMonth, &p.CcYear)
	if err == sql.ErrNoRows {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return &p, nil
}

func upsertProfile(db *sql.DB, p *userProfile) error {
	_, err := db.Exec(`
INSERT INTO user_profiles (user_id, email, name, street_address, city, state, zip_code, country, cc_number, cc_month, cc_year, updated_at)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, CURRENT_TIMESTAMP)
ON CONFLICT(user_id) DO UPDATE SET
  email=excluded.email, name=excluded.name, street_address=excluded.street_address,
  city=excluded.city, state=excluded.state, zip_code=excluded.zip_code,
  country=excluded.country, cc_number=excluded.cc_number, cc_month=excluded.cc_month,
  cc_year=excluded.cc_year, updated_at=CURRENT_TIMESTAMP`,
		p.UserID, p.Email, p.Name, p.StreetAddress, p.City, p.State, p.ZipCode, p.Country, p.CcNumber, p.CcMonth, p.CcYear)
	return err
}

func getOrders(db *sql.DB, userID string) ([]userOrder, error) {
	rows, err := db.Query(`SELECT order_id, placed_at, total_cost_units, total_cost_nanos, total_cost_currency, items_json FROM user_orders WHERE user_id = ? ORDER BY placed_at DESC`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var orders []userOrder
	for rows.Next() {
		var o userOrder
		var placedAt string
		if err := rows.Scan(&o.OrderID, &placedAt, &o.TotalCostUnits, &o.TotalCostNanos, &o.TotalCostCurrency, &o.ItemsJSON); err != nil {
			return nil, err
		}
		o.PlacedAt, _ = time.Parse("2006-01-02 15:04:05", placedAt)
		orders = append(orders, o)
	}
	return orders, rows.Err()
}

func saveOrder(db *sql.DB, userID string, o userOrder) error {
	_, err := db.Exec(`INSERT INTO user_orders (user_id, order_id, placed_at, total_cost_units, total_cost_nanos, total_cost_currency, items_json) VALUES (?, ?, ?, ?, ?, ?, ?)`,
		userID, o.OrderID, o.PlacedAt.UTC().Format("2006-01-02 15:04:05"), o.TotalCostUnits, o.TotalCostNanos, o.TotalCostCurrency, o.ItemsJSON)
	return err
}
