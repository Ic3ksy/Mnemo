# Mnemo

Gestionnaire de presse-papiers pour macOS. L'app n'a pas d'icône dans le Dock : un onglet collé au bord
gauche ou droit de l'écran déploie un panneau latéral. Au menu : historique conservé sans limite (seules les images sont purgées automatiquement),
épinglage, snippets de code colorés, collage au clic et recherche sémantique.

Tout reste sur l'appareil : l'app n'a aucun accès réseau et ne synchronise rien.

## Ouvrir le projet

Ouvrir `Mnemo.xcodeproj` (Xcode 16 ou plus récent). Une seule cible, macOS 14+.
Le dossier `Mnemo/` est lié au projet : tout fichier ajouté dans le Finder est compilé.

La configuration Debug tourne sans compte développeur.

## Avant de publier

1. Cible Mnemo → Signing : choisir l'équipe, remplacer `PRODUCT_BUNDLE_IDENTIFIER` (`com.example.Mnemo`).

## Architecture

| Dossier | Rôle |
| --- | --- |
| `Model/` | Entité Core Data `ClipItem` (modèle défini en code, migrations dans `Persistence`) |
| `Services/` | `ClipStore` : capture, déduplication, épinglage, snippets, purge |
| `Platform/` | Panneau latéral (`EdgePanelController`), popin au pointeur (`CursorPopinController`), surveillance du presse-papiers, raccourci ⌃⌥⌘V, fenêtres |
| `AI/` | Embeddings, description des images (Vision), classement hybride mot-clé + sémantique |
| `Syntax/` | Détection de langage et coloration syntaxique |
| `Views/` | Contenu du panneau latéral, bibliothèque (édition des snippets), réglages |

## Recherche sémantique

La recherche combine trois signaux, tous calculés sur l'appareil (`Mnemo/AI/`) :

- **Mots-clés** sur tout l'historique : texte, titre, et pour les images les étiquettes Vision et le texte reconnu (OCR).
- **Images : CLIP multilingue** (Core ML). La requête, dans une cinquantaine de langues, est comparée
  directement au contenu visuel : « nuages » ou « Wolken » retrouvent une photo de ciel.
- **Texte : embeddings de phrases du système.** Un espace vectoriel par langue, donc la proximité de sens
  fonctionne dans une même langue, pas d'une langue à l'autre. La tour texte de CLIP ne sert qu'aux
  requêtes : mesurée sur du texte contre du texte, elle classe mal.

`EmbeddingProvider` est le point d'extension ; `HybridEmbeddingProvider` est l'implémentation par défaut,
avec repli sur les seuls embeddings système si les modèles ne sont pas dans le bundle.

### Modèles

`Mnemo/AI/Models/` contient deux modèles Core ML quantifiés en 8 bits (213 Mo au total) et le vocabulaire
du tokenizer. Ils sont régénérables avec `Tools/convert_clip.py` (voir l'en-tête du script).

| Fichier | Origine | Licence |
| --- | --- | --- |
| `MnemoTextEncoder.mlpackage`, `clip-vocab.txt` | `sentence-transformers/clip-ViT-B-32-multilingual-v1` | Apache 2.0 |
| `MnemoImageEncoder.mlpackage` | `openai/clip-vit-base-patch32` | MIT |

L'icône est dessinée par `Tools/make_icon.swift`, qui régénère toutes les tailles du catalogue.

Ces licences demandent de conserver leur notice : l'app les affiche dans Réglages › About › Acknowledgements
(textes dans `Mnemo/Resources/Licenses/`). Toute nouvelle dépendance embarquée doit y être ajoutée.
