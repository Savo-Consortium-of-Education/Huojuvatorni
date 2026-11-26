extends RefCounted
## Tasojen määrittelyt.
##
## Jokainen taso on Dictionary. Myöhemmin tänne lisätään erimuotoisia
## torneja (esim. 4 palikkaa kerroksessa, kapeneva torni, kierretty torni...).
## tower.gd lukee näistä arvoista, miten torni rakennetaan.

const LEVELS: Array[Dictionary] = [
	{
		"name": "Klassikko",
		"description": "Perinteinen huojuva torni: 18 kerrosta, kolme palikkaa ristikkäin joka kerroksessa.",
		"layers": 18,
		"blocks_per_layer": 3,
		# Palikan koko: pituus, korkeus, leveys (1 yksikkö ≈ 5 cm oikeassa tornissa)
		"block_size": Vector3(1.5, 0.3, 0.5),
		# Montako palikkaa pitää saada poistettua
		"goal": 10,
		# Ylimpien kerrosten palikoihin ei saa koskea
		"locked_top_layers": 1,
		# 0 = satunnainen torni joka kerta
		"seed": 0,
	},
]


static func count() -> int:
	return LEVELS.size()


static func get_level(index: int) -> Dictionary:
	return LEVELS[clampi(index, 0, LEVELS.size() - 1)]
