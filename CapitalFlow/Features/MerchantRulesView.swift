import SwiftUI

struct MerchantRulesView: View {
    @Environment(Store.self) private var store
    @State private var editing: Rule?
    @State private var adding = false
    var body: some View {
        List {
            Section {
                Text("Vos choix sont mémorisés sur cet iPhone, même après fermeture. Ils sont réutilisés dans les prochains imports et les nouvelles saisies. Les dépenses déjà validées ne sont pas modifiées automatiquement.").font(.subheadline)
                Text("Exemples : Carrefour → Courses, AliExpress → Shopping. Les variantes courantes de libellé bancaire sont reconnues. En cas de conflit, l’application vous laisse choisir.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Commerçants mémorisés") {
                ForEach(store.ledger.rules.sorted { $0.merchant < $1.merchant }) { rule in
                    Button { editing = rule } label: { HStack { Text(rule.merchant); Spacer(); Text(rule.category).foregroundStyle(.secondary); Image(systemName: "pencil") } }
                        .swipeActions { Button("Oublier", role: .destructive) { store.update { $0.rules.removeAll { $0.id == rule.id } } } }
                }
                if store.ledger.rules.isEmpty { Text("Classez une dépense ou ajoutez votre première règle.").foregroundStyle(.secondary) }
                Button("Ajouter une règle", systemImage: "plus") { adding = true }
            }
        }.navigationTitle("Commerçants mémorisés").iPhoneBackNavigation()
            .sheet(isPresented: $adding) { NavigationStack { MerchantRuleEditor() } }
            .sheet(item: $editing) { rule in NavigationStack { MerchantRuleEditor(existing: rule) } }
    }
}

private struct MerchantRuleEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var existing: Rule?
    @State private var pattern = ""
    @State private var category = "Courses"
    var body: some View {
        Form {
            TextField("Commerçant ou texte à reconnaître", text: $pattern).textInputAutocapitalization(.never)
            Picker("Catégorie à appliquer", selection: $category) { ForEach(store.ledger.categories) { Text($0.name).tag($0.name) } }
            Text("Choisissez un nom distinctif. La reconnaissance porte sur des mots entiers, pas sur une partie d’un autre nom.").font(.caption)
            Button("Enregistrer") {
                if store.update({ data in
                    if let existing { data.rules.removeAll { $0.id == existing.id } }
                    MerchantMemory.remember(pattern, category: category, in: &data)
                }) { dismiss() }
            }.disabled(MerchantMemory.key(pattern).isEmpty)
        }.navigationTitle(existing == nil ? "Nouvelle règle" : "Modifier la règle").presentationDragIndicator(.visible)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            .onAppear { if let existing { pattern = existing.merchant; category = existing.category }; if !store.ledger.categories.contains(where: { $0.name == category }) { category = store.ledger.categories.first?.name ?? "Autres" } }
    }
}
