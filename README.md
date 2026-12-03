# 100% DE RÉUSSITE — version Supabase + GitHub Pages

Cette livraison transforme le prototype `soule.html` en une application web connectée à Supabase. Le site est composé de fichiers statiques HTML/CSS/JavaScript ; l'authentification, les données scolaires et les documents sont gérés par Supabase.

## Fonctionnalités incluses

- Inscription élève / parent, connexion e-mail + mot de passe, déconnexion et réinitialisation du mot de passe.
- Profils utilisateurs et rôles `student`, `parent`, `teacher`, `admin`, `super_admin`.
- Tableau de bord administratif et statistiques des effectifs.
- Dossiers d'admission, téléversement des pièces jointes, validation/refus par l'administration.
- Lien parent-enfant créé lors de l'approbation d'un dossier soumis par un compte parent.
- Bulletins, saisie des notes, coefficients et calcul de la moyenne.
- Emploi du temps par classe.
- Déclarations de paiement, validation par l'administration et historique des statuts.
- Gestion des enseignants, annonces, actualités et livres.
- Messages de contact enregistrés dans la base.
- Sécurité côté base de données avec Row Level Security (RLS) et bucket privé pour les documents.

## Fichiers

- `index.html` : interface du site.
- `styles.css` : présentation adaptative pour téléphone et ordinateur.
- `app.js` : logique applicative et appels Supabase.
- `supabase-config.js` : URL et clé publique du projet Supabase.
- `supabase-schema.sql` : tables, fonctions, politiques RLS, stockage privé et classes de départ.

## 1. Créer ou choisir le projet Supabase

Utilisez un projet Supabase réservé à **100% DE RÉUSSITE**. Dans le tableau de bord du projet :

1. Ouvrez **SQL Editor**.
2. Créez une nouvelle requête.
3. Copiez tout le contenu de `supabase-schema.sql` et exécutez-le.
4. Vérifiez que les tables ont été créées dans **Table Editor** et que le bucket privé `school-documents` apparaît dans **Storage**.

Le script active les politiques RLS pour les tables. Ne désactivez pas RLS pour résoudre une erreur d'accès.

## 2. Configurer l'authentification e-mail

Dans **Authentication > Sign In / Providers**, activez le fournisseur Email.

Dans **Authentication > URL Configuration**, ajoutez l'adresse réelle du site GitHub Pages dans :

- **Site URL** : `https://VOTRE-NOM.github.io/VOTRE-DEPOT/`
- **Redirect URLs** : `https://VOTRE-NOM.github.io/VOTRE-DEPOT/` et, si nécessaire, `https://VOTRE-NOM.github.io/VOTRE-DEPOT/**`

Remplacez ces exemples par l'URL exacte de votre dépôt. L'envoi des e-mails de confirmation et de réinitialisation dépend aussi de la configuration SMTP / e-mail de votre projet Supabase.

## 3. Configurer la clé publique dans le site

Dans Supabase, ouvrez **Project Settings > API** (ou **Connect**, selon l'interface) et récupérez :

- le **Project URL** ;
- la clé **publishable** (ou l'ancienne clé `anon`).

Ouvrez `supabase-config.js` et remplacez les deux valeurs d'exemple :

```js
window.SUPABASE_CONFIG = {
  url: 'https://VOTRE-PROJET.supabase.co',
  anonKey: 'VOTRE_CLE_PUBLISHABLE_OU_ANON'
};
```

Cette clé publique peut se trouver dans le code d'un site web, à condition que les politiques RLS soient correctement appliquées. **Ne mettez jamais la clé `service_role` ou une clé secrète dans ce fichier, dans GitHub ou dans le navigateur.**

## 4. Créer le premier super administrateur

1. Ouvrez le site une première fois après avoir configuré Supabase.
2. Créez votre compte avec votre adresse e-mail professionnelle.
3. Confirmez l'adresse si la confirmation e-mail est activée.
4. Dans Supabase **SQL Editor**, exécutez cette requête en remplaçant l'adresse par celle du compte que vous venez de créer :

```sql
update public.profiles
set role = 'super_admin'
where email = 'votre.adresse@example.com';
```

5. Déconnectez-vous du site, puis reconnectez-vous. Le menu Administration doit apparaître.

L'inscription publique ne permet de créer que des comptes Élève ou Parent. Les droits administratifs ne sont jamais attribués par le formulaire public.

## 5. Publier sur GitHub Pages

1. Ouvrez votre dépôt GitHub.
2. Téléversez à la racine du dépôt les cinq fichiers : `index.html`, `styles.css`, `app.js`, `supabase-config.js`, `README.md`.
3. Gardez `supabase-schema.sql` dans le dépôt si vous souhaitez conserver le script d'installation avec le projet.
4. Ouvrez **Settings > Pages**.
5. Dans **Build and deployment**, choisissez **Deploy from a branch**, puis la branche `main` et le dossier `/ (root)`.
6. Enregistrez et attendez que GitHub Pages publie le site.
7. Copiez l'URL publiée et ajoutez-la aux URL autorisées dans Supabase (étape 2).

Le dépôt peut être public : seuls le Project URL et la clé publique doivent être présents dans `supabase-config.js`. Ne publiez aucune clé secrète ni donnée réelle d'élève dans le dépôt.

## 6. Vérification après publication

Effectuez ces tests dans cet ordre :

1. Créer un compte élève et un compte parent.
2. Confirmer l'e-mail, puis tester la connexion.
3. Compléter le profil et enregistrer une photo.
4. Soumettre un dossier d'inscription avec une petite pièce jointe PDF ou image.
5. Se connecter au compte super administrateur et valider le dossier.
6. Vérifier l'apparition de l'élève dans les effectifs et le menu de saisie des notes.
7. Ajouter une note, une annonce, un enseignant, un cours d'emploi du temps et un livre.
8. Se reconnecter au compte élève et vérifier bulletin, annonces, emploi du temps et bibliothèque.
9. Déclarer un paiement puis confirmer ou rejeter cette déclaration depuis l'administration.

## Stockage et confidentialité

Les dossiers, profils, inscriptions, notes, paiements, messages, annonces, demandes de livres et emplois du temps sont enregistrés dans Supabase PostgreSQL. Les pièces jointes et les photos sont déposées dans le bucket privé Supabase Storage ; les documents sont ouverts au moyen de liens temporaires signés après contrôle des droits.

Aucune donnée métier ni session d'authentification n'est persistée dans le navigateur. La session Supabase reste uniquement en mémoire pendant que la page est ouverte ; après actualisation ou fermeture de l'onglet, l'utilisateur doit se reconnecter. Le code de l'application ne fait appel ni à `localStorage`, ni à `sessionStorage`.

## Limites à connaître

- GitHub Pages héberge les fichiers front-end ; Supabase fournit le backend. Il n'y a pas de serveur privé traditionnel à déployer sur GitHub Pages.
- La déclaration d'un paiement n'est pas un paiement en ligne. Le statut « confirmé » est donné après vérification par la comptabilité. Aucun opérateur Mobile Money / carte bancaire n'est branché.
- Les frais et coordonnées officielles de l'école restent à compléter.
- Les données personnelles et documents de mineurs doivent être traités avec l'autorisation de l'établissement et des responsables légaux. Testez d'abord avec des comptes et documents fictifs.
- La validation technique finale nécessite l'exécution du script SQL dans le projet Supabase ciblé et un test réel après configuration des deux valeurs publiques.
