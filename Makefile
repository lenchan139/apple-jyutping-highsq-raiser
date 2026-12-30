.PHONY: build lists clean

build:
	swiftc -O train_tyim.swift -o train_tyim

lists:
	python3 build_lists.py

clean:
	rm -f train_tyim *.dict.yaml essay-cantonese.txt edb_hk_primary.txt top_chars.tsv top_words.tsv edb_chars.tsv edb_words.tsv top_*.yaml edb_*.yaml
