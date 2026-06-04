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

func (fe *frontendServer) ordersHandler(w http.ResponseWriter, r *http.Request) {
	log := r.Context().Value(ctxKeyLog{}).(logrus.FieldLogger)
	orders, err := getOrders(fe.db, profileKey(r))
	if err != nil {
		log.WithField("error", err).Warn("failed to get orders")
	}
	if err := templates.ExecuteTemplate(w, "orders", injectCommonTemplateData(r, map[string]interface{}{
		"orders": orders,
	})); err != nil {
		log.Println(err)
	}
}
