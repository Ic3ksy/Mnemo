# Mnemo

Gestionnaire de presse-papiers pour macOS (avec compagnon iPhone/iPad). Sur Mac, l'app n'a pas d'icône
dans le Dock : un onglet collé au bord gauche ou droit de l'écran déploie un panneau latéral. Au menu : historique avec purge
automatique, snippets de code colorés, synchronisation iCloud et recherche sémantique locale.

## Ouvrir le projet

Ouvrir `Mnemo.xcodeproj` (Xcode 16 ou plus récent). Une seule cible multiplateforme, macOS 14+ / iOS 17+.
Le dossier `Mnemo/` est synchronisé avec le projet : tout fichier ajouté dans le Finder est compilé.

La configuration **Debug** tourne sans compte développeur (sandbox seule, pas d'iCloud).
La configuration **Release** active CloudKit (`MNEMO_CLOUDKIT`) et demande une signature.

## Avant de publier

1. Cible Mnemo → Signing : choisir l'équipe, remplacer `PRODUCT_BUNDLE_IDENTIFIER` (`com.example.Mnemo`).
2. Créer le container iCloud dans le portail développeur et mettre son identifiant dans le réglage de
   build `MNEMO_ICLOUD_CONTAINER` (préfixe `iCloud.` avec un I majuscule). Il est repris automatiquement
   par les entitlements et par `Info.plist`.
3. Lancer une fois l'app signée en développement pour créer le schéma CloudKit, puis le déployer en
   production depuis CloudKit Console.
4. Passer `aps-environment` à `production` dans `Config/*.entitlements` pour la build App Store.
5. Ajouter l'icône dans `Assets.xcassets/AppIcon`.

## Architecture

| Dossier | Rôle |
| --- | --- |
| `Model/` | Entité Core Data `ClipItem` (modèle défini en code) et `NSPersistentCloudKitContainer` |
| `Services/` | `ClipStore` : capture, déduplication, épinglage, snippets, purge |
| `Platform/` | Panneau latéral (`EdgePanelController`), surveillance du presse-papiers, raccourci ⌃⌥⌘V, fenêtres |
| `AI/` | Embeddings, description des images (Vision), classement hybride mot-clé + sémantique |
| `Syntax/` | Détection de langage et coloration syntaxique |
| `Views/` | Contenu du panneau latéral, bibliothèque (édition des snippets), réglages |

## Recherche sémantique

La recherche combine trois signaux, tous calculés sur l'appareil (`Mnemo/AI/`) :

- **Mots-clés** sur le texte, le titre, et pour les images les étiquettes Vision et le texte reconnu (OCR).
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

Ces licences demandent de conserver leur notice : prévoir une page de mentions dans l'app avant publication.
