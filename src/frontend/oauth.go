package main

import (
	"context"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"time"

	"golang.org/x/oauth2"
	"golang.org/x/oauth2/google"
)

const (
	cookieUser       = cookiePrefix + "user"
	cookieOAuthState = cookiePrefix + "oauth_state"
)

type oauthUser struct {
	ID      string `json:"id"`
	Email   string `json:"email"`
	Name    string `json:"name"`
	Picture string `json:"picture"`
}

func (fe *frontendServer) oauthConfig() *oauth2.Config {
	return &oauth2.Config{
		ClientID:     fe.googleClientID,
		ClientSecret: fe.googleClientSecret,
		RedirectURL:  fe.oauthRedirectURL,
		Scopes:       []string{"openid", "email", "profile"},
		Endpoint:     google.Endpoint,
	}
}

func currentUser(r *http.Request) *oauthUser {
	if os.Getenv("DISABLE_AUTH") == "true" {
		return &oauthUser{
			ID:      "dev-user",
			Email:   "dev@local",
			Name:    "Dev User",
			Picture: "",
		}
	}
	c, err := r.Cookie(cookieUser)
	if err != nil || c.Value == "" {
		return nil
	}
	raw, err := base64.StdEncoding.DecodeString(c.Value)
	if err != nil {
		return nil
	}
	var u oauthUser
	if err := json.Unmarshal(raw, &u); err != nil {
		return nil
	}
	return &u
}

func (fe *frontendServer) authGoogleHandler(w http.ResponseWriter, r *http.Request) {
	if fe.googleClientID == "" {
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusServiceUnavailable)
		fmt.Fprint(w, `{"error":"oauth not configured"}`)
		return
	}

	b := make([]byte, 16)
	if _, err := rand.Read(b); err != nil {
		http.Error(w, "internal error", http.StatusInternalServerError)
		return
	}
	state := hex.EncodeToString(b)

	http.SetCookie(w, &http.Cookie{
		Name:     cookieOAuthState,
		Value:    state,
		MaxAge:   600,
		HttpOnly: true,
	})

	url := fe.oauthConfig().AuthCodeURL(state)
	http.Redirect(w, r, url, http.StatusFound)
}

func (fe *frontendServer) authGoogleCallbackHandler(w http.ResponseWriter, r *http.Request) {
	stateCookie, err := r.Cookie(cookieOAuthState)
	if err != nil || stateCookie.Value != r.URL.Query().Get("state") {
		http.Redirect(w, r, baseUrl+"/", http.StatusFound)
		return
	}

	http.SetCookie(w, &http.Cookie{
		Name:   cookieOAuthState,
		Value:  "",
		MaxAge: -1,
	})

	token, err := fe.oauthConfig().Exchange(context.Background(), r.URL.Query().Get("code"))
	if err != nil {
		http.Redirect(w, r, baseUrl+"/", http.StatusFound)
		return
	}

	client := fe.oauthConfig().Client(context.Background(), token)
	resp, err := client.Get("https://www.googleapis.com/oauth2/v2/userinfo")
	if err != nil {
		http.Redirect(w, r, baseUrl+"/", http.StatusFound)
		return
	}
	defer resp.Body.Close()

	var u oauthUser
	if err := json.NewDecoder(resp.Body).Decode(&u); err != nil {
		http.Redirect(w, r, baseUrl+"/", http.StatusFound)
		return
	}

	// Migrate any anonymous cart items into the user's persistent cart.
	if anonID := sessionID(r); anonID != "" {
		userCartID := "user:" + u.ID
		if anonCart, err := fe.getCart(r.Context(), anonID); err == nil && len(anonCart) > 0 {
			for _, item := range anonCart {
				_ = fe.insertCart(r.Context(), userCartID, item.GetProductId(), item.GetQuantity())
			}
			_ = fe.emptyCart(r.Context(), anonID)
		}
	}

	raw, err := json.Marshal(u)
	if err != nil {
		http.Redirect(w, r, baseUrl+"/", http.StatusFound)
		return
	}

	http.SetCookie(w, &http.Cookie{
		Name:     cookieUser,
		Value:    base64.StdEncoding.EncodeToString(raw),
		Path:     "/",
		MaxAge:   int((72 * time.Hour).Seconds()),
		HttpOnly: true,
	})

	http.Redirect(w, r, baseUrl+"/", http.StatusFound)
}

func (fe *frontendServer) logoutHandler(w http.ResponseWriter, r *http.Request) {
	http.SetCookie(w, &http.Cookie{
		Name:   cookieUser,
		Value:  "",
		Path:   "/",
		MaxAge: -1,
	})
	http.Redirect(w, r, baseUrl+"/", http.StatusFound)
}
