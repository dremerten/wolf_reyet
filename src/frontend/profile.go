package main

import (
	"encoding/base64"
	"encoding/json"
	"net/http"

	"github.com/sirupsen/logrus"
)

func profileKey(r *http.Request) string {
	if c, err := r.Cookie("shop_user"); err == nil {
		data, err := base64.StdEncoding.DecodeString(c.Value)
		if err == nil {
			var u struct {
				ID string `json:"id"`
			}
			if json.Unmarshal(data, &u) == nil && u.ID != "" {
				return "oauth:" + u.ID
			}
		}
	}
	return "session:" + sessionID(r)
}

func (fe *frontendServer) profileHandler(w http.ResponseWriter, r *http.Request) {
	log := r.Context().Value(ctxKeyLog{}).(logrus.FieldLogger)
	profile, err := getProfile(fe.db, profileKey(r))
	if err != nil {
		log.WithField("error", err).Warn("failed to get profile")
	}
	saved := r.URL.Query().Get("saved") == "1"
	if err := templates.ExecuteTemplate(w, "profile", injectCommonTemplateData(r, map[string]interface{}{
		"profile": profile,
		"saved":   saved,
	})); err != nil {
		log.Println(err)
	}
}

func (fe *frontendServer) updateProfileHandler(w http.ResponseWriter, r *http.Request) {
	p := &userProfile{
		UserID:        profileKey(r),
		Email:         r.FormValue("email"),
		Name:          r.FormValue("name"),
		StreetAddress: r.FormValue("street_address"),
		City:          r.FormValue("city"),
		State:         r.FormValue("state"),
		ZipCode:       r.FormValue("zip_code"),
		Country:       r.FormValue("country"),
		CcNumber:      r.FormValue("credit_card_number"),
		CcMonth:       r.FormValue("credit_card_expiration_month"),
		CcYear:        r.FormValue("credit_card_expiration_year"),
	}
	if err := upsertProfile(fe.db, p); err != nil {
		log := r.Context().Value(ctxKeyLog{}).(logrus.FieldLogger)
		log.WithField("error", err).Warn("failed to save profile")
	}
	http.Redirect(w, r, baseUrl+"/profile?saved=1", http.StatusFound)
}

// protoOrderItem matches the JSON shape produced by the old json.Marshal(*pb.OrderItem) calls.
type protoOrderItem struct {
	Item struct {
		ProductId string `json:"product_id"`
		Quantity  int32  `json:"quantity"`
	} `json:"item"`
	Cost struct {
		CurrencyCode string `json:"currency_code"`
		Units        int64  `json:"units"`
		Nanos        int32  `json:"nanos"`
	} `json:"cost"`
}

func decodeOrderItems(raw string) []savedOrderItem {
	// Try new flat format first.
	var items []savedOrderItem
	if err := json.Unmarshal([]byte(raw), &items); err == nil && len(items) > 0 && items[0].Quantity > 0 {
		return items
	}
	// Fall back to old proto-marshaled format.
	var old []protoOrderItem
	if err := json.Unmarshal([]byte(raw), &old); err != nil || len(old) == 0 {
		return nil
	}
	for _, o := range old {
		lineNanos := o.Cost.Nanos * o.Item.Quantity
		lineUnits := o.Cost.Units*int64(o.Item.Quantity) + int64(lineNanos)/1_000_000_000
		lineNanos = lineNanos % 1_000_000_000
		items = append(items, savedOrderItem{
			ProductID:   o.Item.ProductId,
			ProductName: o.Item.ProductId,
			Quantity:    o.Item.Quantity,
			UnitUnits:   o.Cost.Units,
			UnitNanos:   o.Cost.Nanos,
			Currency:    o.Cost.CurrencyCode,
			LineUnits:   lineUnits,
			LineNanos:   lineNanos,
		})
	}
	return items
}

func (fe *frontendServer) ordersHandler(w http.ResponseWriter, r *http.Request) {
	log := r.Context().Value(ctxKeyLog{}).(logrus.FieldLogger)
	orders, err := getOrders(fe.db, profileKey(r))
	if err != nil {
		log.WithField("error", err).Warn("failed to get orders")
	}
	for i := range orders {
		orders[i].Items = decodeOrderItems(orders[i].ItemsJSON)
	}
	if err := templates.ExecuteTemplate(w, "orders", injectCommonTemplateData(r, map[string]interface{}{
		"orders": orders,
	})); err != nil {
		log.Println(err)
	}
}
