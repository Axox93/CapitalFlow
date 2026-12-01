# CapitalFlow

Application iOS 26 native, Swift 6 / SwiftUI, interface française, euros, stockage SwiftData local. Le dépôt ne contient aucune donnée réelle, aucun secret et aucune maquette appartenant à un tiers.

## Ouvrir et compiler

Sur Mac avec Xcode 26 et le SDK iOS 26 :

```sh
brew install xcodegen
xcodegen generate
open CapitalFlow.xcodeproj
```

Pour installer sur iPhone, sélectionnez votre équipe dans Signing & Capabilities et réactivez la signature (`CODE_SIGNING_ALLOWED=YES`). Activez l’App Group `group.fr.capitalflow.shared` pour les deux cibles et le conteneur CloudKit `iCloud.fr.capitalflow.app` pour l’application (ou adaptez ces identifiants à votre compte). Créez le type CloudKit `CapitalFlowBackup` avec les champs `payload` (Asset) et `updated` (Date), puis déployez son schéma en production pour une distribution. L’archive `.app` produite par GitHub n’est pas signée et ne s’installe pas directement sur un iPhone. TestFlight et la distribution nécessitent les certificats Apple et une configuration dédiée ; aucun certificat n’est publié ici.

GitHub Actions génère le projet, compile pour iPhone, prépare l’IPA non signé et lance les tests unitaires et les tests d’interface sur simulateur. Les journaux, résultats XCTest, captures et l’application sont conservés comme artefacts.

## Nouveautés 1.2.1

- Les propositions interprétables issues d’Apple Intelligence et des autres moteurs texte ne sont plus écartées uniquement parce que leur extrait diffère du texte OCR. Elles apparaissent comme incertaines, avec correction du commerçant, de la date, du montant, du type et de la catégorie, puis confirmation individuelle obligatoire sur le document original. Les champs absents ou illisibles ne sont pas complétés automatiquement. L’IA peut se tromper : une confirmation humaine ne constitue pas une preuve automatique.

## Historique 1.2.0

- Validation d’un import et apprentissage des catégories dans une unique sauvegarde SwiftData. L’application n’effectue plus une sauvegarde et un rafraîchissement widget par commerçant. Les contrôles de l’aperçu utilisent des identifiants stables et ignorent les callbacks tardifs après son effacement ; une confirmation reste affichée après enregistrement au lieu de fermer l’écran.
- Mémoire locale des commerçants : vos catégories confirmées sont réutilisées malgré les variantes de libellé, par exemple `CB CARREFOUR PARIS` et `CARREFOUR CITY LYON`, ou `ALIEXPRESS.COM`. Aucune catégorie n’est imposée par le nom de marque : elle vient de votre choix. Les règles ambiguës ne sont pas appliquées automatiquement. L’écran Réglages → Commerçants mémorisés permet de modifier ou d’oublier les associations.
- Photos et captures sélectionnables directement dans la photothèque. Avec DeepSeek et `deepseek-flash`, le mode image transmet une copie JPEG orientée, limitée à 4 096 pixels et 8 Mo, après affichage et autorisation de l’image exacte. Le mode texte uniquement reste disponible. Modifier le texte OCR ne masque pas l’image : retouchez la capture avant sélection si nécessaire.
- L’extraction image n’est pas une preuve d’exactitude. Les informations proposées sont signalées comme issues de la vision ; chaque opération exige une confirmation individuelle sur l’image, en plus de la validation finale. Une date complète absente n’est pas déduite : vous pouvez choisir explicitement une date de remplacement puis corriger la date de chaque ligne. Aucun enregistrement automatique d’une sortie du modèle.
- Régression testée : validation réelle d’un import dans un stockage de test isolé, maintien de l’application ouverte, redémarrage puis réutilisation de la catégorie mémorisée. Le signalement de fermeture concernait un iPhone 17 Pro Max sous iOS 26.1 ; sans fichier de crash ni cet appareil connecté, les tests de simulateur ne constituent pas une reproduction de son crash exact.

## Historique 1.1.0

- Bouton Retour visible sur les écrans de détail, geste natif de retour depuis le bord gauche et indicateur de glissement des feuilles. Le clavier des écrans concernés se masque par glissement.
- Sélection de fichiers sans filtrage restrictif des métadonnées Drive : le sélecteur importe une copie locale, puis l’application contrôle son contenu. Lecture coordonnée des fichiers, traitement hors du fil d’affichage et erreurs explicites ; PDF reconnu même sans extension `.pdf`, CSV générique reconnu par son en-tête, orientation EXIF des images prise en compte.
- Choix du moteur d’extraction dans l’import : Apple Intelligence, règles locales, DeepSeek, Gemini, Groq ou API compatible. Avant chaque analyse externe, affichage du texte exact, du serveur, du modèle et du nombre de lots pour autorisation. Aucune transaction n’est enregistrée avant la validation de l’aperçu.
- DeepSeek utilise le modèle `deepseek-flash` par défaut et le mode JSON sans raisonnement pour l’extraction. L’ancien modèle par défaut `deepseek-chat` est remplacé par ce modèle disponible ; une autre valeur personnalisée est conservée. La clé API est configurée dans Réglages et stockée dans le Keychain. Aucun secret n’est fourni par l’application.
- Écran Apple Intelligence avec diagnostic précis et actualisation au retour dans l’app. Le choix du moteur peut être activé dans CapitalFlow ; sous iOS 26, l’activation système s’effectue par l’utilisateur dans Réglages → Apple Intelligence et Siri. L’application ne peut ni télécharger le modèle à la place d’iOS ni contourner la compatibilité matérielle ou régionale.

## Fonctions présentes

- Cinq onglets, cartes bleu nuit / émeraude, modes clair/sombre, masquage des montants, choix d’espace depuis l’accueil.
- Comptes personnalisables, archivage et suppression avec confirmation, historique mensuel éditable, versements/retraits, patrimoine brut/net, graphiques Swift Charts.
- Transactions manuelles, filtres, recherche, statistiques, catégories et sous-catégories, règles apprises des corrections.
- Import CSV avec champs entre guillemets, extraction PDFKit et OCR Vision, aperçu modifiable, validation humaine et détection de doublons dans le fichier et la base.
- Assistant local Foundation Models lorsque disponible, bilan déterministe sans IA sinon, historique de conversations. Moteurs HTTPS compatibles configurables, clé Keychain et accord explicite avant chaque envoi externe.
- Budgets, alertes lorsque les données sont modifiées en premier plan, rappel mensuel, détection simple de récurrences, abonnements manuels, objectifs, simulation de trois rendements, crédits et historique du capital remboursé.
- Bilan mensuel déterministe à la demande, commentaire Apple Intelligence facultatif, PDF, transactions CSV, sauvegarde/restauration JSON, verrouillage appareil, effacement local.
- Mode démonstration en mémoire, désactivé par défaut. L’activer ne remplace pas les données réelles.

## Limites explicites de cette première version

- Les transferts CloudKit privés sont manuels, avec confirmation et remplacement complet, sans fusion ni synchronisation automatique multi-appareils. Le widget WidgetKit est fourni et ne partage le patrimoine qu’après activation explicite ; ces deux fonctions nécessitent des capacités Apple configurées et restent à valider sur appareil signé. Une sauvegarde JSON peut aussi être enregistrée dans iCloud Drive via le sélecteur iOS.
- Le bilan est calculé automatiquement à l’ouverture de son écran pour le mois choisi ; il n’y a pas de génération PDF en arrière-plan ni de tâche serveur.
- L’OCR extrait le texte ; le parseur conservateur reconnaît les lignes complètes `jj/mm/aaaa libellé montant signé`. Apple Intelligence ou le moteur externe choisi peuvent proposer une extraction structurée, par lots de 6 000 caractères avec chevauchement. Une correspondance exacte avec le texte source distingue les propositions corroborées. Depuis la version 1.2.1, une proposition sans cette preuve reste visible mais nécessite une confirmation individuelle sur le document original. Les champs absents ou illisibles ne sont pas complétés. La vérification humaine est obligatoire et ne garantit pas l’exactitude du modèle. Sans moteur IA disponible, les relevés complexes exigent correction du texte ou saisie manuelle. Limites : 30 Mo, 100 pages, 500 000 caractères pour l’extraction IA. Une interface de recadrage photo reste à ajouter.
- La détection de doublons utilise compte, date, montant, type et commerçant normalisé : deux achats réellement identiques le même jour peuvent être exclus. La saisie manuelle passe par la même protection. Il faut modifier le libellé commerçant pour distinguer ces cas après vérification.
- Les mouvements ne recalculent pas les soldes : ceux-ci sont les instantanés mensuels saisis par l’utilisateur. Les virements internes sont exclus des revenus/dépenses ; saisissez les apports/retraits correspondants dans les deux comptes pour neutraliser l’impact global sur la performance.
- Le patrimoine net historique utilise la dette restante actuelle. Le capital remboursé est distinct des intérêts et doit être saisi explicitement. La projection n’inclut pas frais, impôts ou inflation.
- Les objectifs peuvent partager des comptes : leurs progressions ne constituent pas des réserves indépendantes. Ils n’augmentent jamais le patrimoine.
- Les échanges IA ne disposent d’aucun outil d’écriture : seules les suggestions de catégorie d’import sont appliquées à l’aperçu, validable ou annulable. L’assistant s’appuie sur un bilan local des six derniers mois ; les questions hors de ces agrégats peuvent nécessiter une consultation manuelle. Aucun moteur externe n’a été testé avec une clé réelle.
- La preuve textuelle automatique concerne le mode texte. En analyse directe de photo, une transcription produite par DeepSeek n’est pas une preuve indépendante : chaque opération exige une confirmation individuelle sur l’image. Aucun appel Vision réel avec une clé DeepSeek n’est inclus dans les tests CI.
- Pas de connexion bancaire automatique, d’ordres d’investissement, ni d’envoi automatique de documents. Les notifications de budget sont évaluées quand l’app enregistre des modifications ; aucun contrôle continu en arrière-plan.
- Le stockage est protégé par le système iOS et son sandbox ; le verrouillage de l’interface ne constitue pas un chiffrement applicatif supplémentaire. Les exports sont en clair. Les clés sont `WhenUnlockedThisDeviceOnly` et exclues des sauvegardes JSON.

## Architecture

`Core/Domain.swift` : données Codable et calculs en centimes / Decimal. `Core/Store.swift` : état observable, couche de persistance SwiftData et opérations transactionnelles. `Features/ImportViewModel.swift` : lecture, préparation et extraction des documents. `Features/` : vues SwiftUI et état des formulaires. `Services/` : extraction, IA, export et sécurité. Un enregistrement SwiftData contient un document JSON versionné ; c’est un compromis pour garantir une sauvegarde atomique, pas une base relationnelle optimisée pour plusieurs centaines de milliers de transactions.

## Tests

XCTest vérifie les centimes, la capitalisation, l’exclusion des virements, les remboursements, les apports hors performance, les CSV avec séparateurs cités, les doublons, le refus des données incomplètes, la persistance SwiftData, le remplacement d’un mois, la sauvegarde/restauration et l’isolation du mode démonstration.

Les tests d’import couvrent aussi les fichiers à extension générique, le décodage JSON externe, le rejet des montants sans preuve source, les réponses tronquées, les lots bornés et la capture immuable du texte et du fournisseur avant consentement. Les tests d’interface vérifient le bouton Retour, le geste de bord, l’ouverture/annulation du sélecteur, l’aperçu sans sauvegarde et l’accès au diagnostic Apple Intelligence. Le fournisseur Google Drive réel, l’activation système d’Apple Intelligence et un appel DeepSeek avec une clé réelle doivent être vérifiés sur un appareil équipé et configuré ; ils ne sont pas simulés comme des succès réseau.

La compilation et ces tests sont exécutés sur GitHub Actions. Une validation visuelle et ergonomique sur iPhone, l’OCR sur plusieurs relevés réels, Face ID et Apple Intelligence sur matériel compatible restent nécessaires avant utilisation quotidienne avec des données réelles. Ne considérez pas un build vert comme une validation de sécurité ou une recette exhaustive des 18 rubriques du cahier des charges.

## Documentation technique consultée

- [Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/generating-content-and-performing-tasks-with-foundation-models)
- [SwiftData et CloudKit](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices)
- [Groq](https://console.groq.com/docs/overview)
- [Gemini, compatibilité OpenAI](https://ai.google.dev/gemini-api/docs/openai)
- [DeepSeek](https://api-docs.deepseek.com/)
