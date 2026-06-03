package main

import (
	"encoding/json"
	"os"
	"sync"
)

var (
	stockMu     sync.RWMutex
	stockLevels map[string]int
)

func loadInventory() {
	data, err := os.ReadFile("inventory.json")
	if err != nil {
		stockLevels = make(map[string]int)
		return
	}
	var m map[string]int
	if err := json.Unmarshal(data, &m); err != nil {
		stockLevels = make(map[string]int)
		return
	}
	stockLevels = m
}

func getStock(productID string) int {
	stockMu.RLock()
	defer stockMu.RUnlock()
	if n, ok := stockLevels[productID]; ok {
		return n
	}
	return 99
}

func decrementStock(productID string, qty int) {
	stockMu.Lock()
	defer stockMu.Unlock()
	if n, ok := stockLevels[productID]; ok {
		n -= qty
		if n < 0 {
			n = 0
		}
		stockLevels[productID] = n
	}
}
