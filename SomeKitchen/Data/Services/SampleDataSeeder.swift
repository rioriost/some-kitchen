import Foundation
import SwiftData

public enum SampleDataSeeder {
    @MainActor
    @discardableResult
    public static func seedIfEmpty(
        context: ModelContext,
        referenceDate: BusinessDate = .today()
    ) throws -> Bool {
        let recipeCount = try context.fetchCount(FetchDescriptor<RecipeEntity>())
        let ingredientCount = try context.fetchCount(FetchDescriptor<IngredientEntity>())
        let categoryCount = try context.fetchCount(FetchDescriptor<CategoryEntity>())
        let supplierCount = try context.fetchCount(FetchDescriptor<SupplierEntity>())

        guard recipeCount == 0,
              ingredientCount == 0,
              categoryCount == 0,
              supplierCount == 0 else {
            return false
        }

        try seedSampleData(context: context, referenceDate: referenceDate)
        return true
    }

    @MainActor
    public static func seedSampleData(
        context: ModelContext,
        referenceDate: BusinessDate = .today()
    ) throws {
        let repository = KitchenRepository(context: context)
        let categories = try seedCategories(repository: repository)
        let suppliers = try seedSuppliers(repository: repository)
        let ingredients = try seedIngredients(repository: repository, suppliers: suppliers)
        let recipes = try seedRecipes(
            repository: repository,
            categories: categories,
            ingredients: ingredients
        )
        try seedTodayMenuPlan(
            repository: repository,
            referenceDate: referenceDate,
            recipes: recipes
        )
    }
}

// MARK: - Private Seeding Helpers

private extension SampleDataSeeder {
    struct IngredientSeed {
        let name: String
        let aliases: [String]
        let defaultUnit: MeasurementUnit
        let supplierName: String
        let packQuantity: Decimal?
        let packUnit: MeasurementUnit?
        let isStaple: Bool
    }

    struct RecipeIngredientSeed {
        let ingredientName: String
        let amountKind: AmountKind
        let quantity: Decimal?
        let unit: MeasurementUnit
        let qualitative: QualitativeAmount?
        let note: String

        static func quantified(
            _ ingredientName: String,
            _ quantity: Decimal,
            _ unit: MeasurementUnit,
            note: String = ""
        ) -> RecipeIngredientSeed {
            RecipeIngredientSeed(
                ingredientName: ingredientName,
                amountKind: .quantified,
                quantity: quantity,
                unit: unit,
                qualitative: nil,
                note: note
            )
        }

        static func qualitative(
            _ ingredientName: String,
            _ qualitative: QualitativeAmount,
            unit: MeasurementUnit = .gram,
            note: String = ""
        ) -> RecipeIngredientSeed {
            RecipeIngredientSeed(
                ingredientName: ingredientName,
                amountKind: .qualitative,
                quantity: nil,
                unit: unit,
                qualitative: qualitative,
                note: note
            )
        }
    }

    struct RecipeSeed {
        let name: String
        let categoryName: String
        let baseQuantity: Decimal
        let baseUnit: RecipeBaseUnit
        let notes: String
        let ingredients: [RecipeIngredientSeed]
        let steps: [String]
    }

    @MainActor
    static func seedCategories(
        repository: KitchenRepository
    ) throws -> [String: CategoryEntity] {
        let names = ["惣菜", "弁当", "副菜", "汁物"]
        var map = Dictionary(
            uniqueKeysWithValues: try repository.fetchCategories().map { ($0.name, $0) }
        )
        for name in names where map[name] == nil {
            map[name] = try repository.createCategory(name: name)
        }
        return map
    }

    @MainActor
    static func seedSuppliers(
        repository: KitchenRepository
    ) throws -> [String: SupplierEntity] {
        let names = ["スーパー", "八百屋", "業務用食材店"]
        var map = Dictionary(
            uniqueKeysWithValues: try repository.fetchSuppliers().map { ($0.name, $0) }
        )
        for name in names where map[name] == nil {
            map[name] = try repository.createSupplier(name: name)
        }
        return map
    }

    @MainActor
    static func seedIngredients(
        repository: KitchenRepository,
        suppliers: [String: SupplierEntity]
    ) throws -> [String: IngredientEntity] {
        var map = Dictionary(
            uniqueKeysWithValues: try repository.fetchIngredients().map { ($0.name, $0) }
        )
        for seed in ingredientSeeds() where map[seed.name] == nil {
            map[seed.name] = try repository.createIngredient(
                name: seed.name,
                aliases: seed.aliases,
                defaultUnit: seed.defaultUnit,
                defaultSupplier: suppliers[seed.supplierName],
                purchasePackQuantity: seed.packQuantity,
                purchasePackUnit: seed.packUnit,
                isStaple: seed.isStaple
            )
        }
        return map
    }

    static func ingredientSeeds() -> [IngredientSeed] {
        primaryIngredientSeeds() + supportingIngredientSeeds()
    }

    static func primaryIngredientSeeds() -> [IngredientSeed] {
        [
            IngredientSeed(
                name: "にんじん", aliases: ["人参"], defaultUnit: .gram,
                supplierName: "八百屋", packQuantity: 500, packUnit: .gram, isStaple: false
            ),
            IngredientSeed(
                name: "乾燥ひじき", aliases: ["ひじき"], defaultUnit: .gram,
                supplierName: "スーパー", packQuantity: nil, packUnit: nil, isStaple: false
            ),
            IngredientSeed(
                name: "ごぼう", aliases: ["牛蒡"], defaultUnit: .gram,
                supplierName: "八百屋", packQuantity: nil, packUnit: nil, isStaple: false
            ),
            IngredientSeed(
                name: "大根", aliases: ["だいこん"], defaultUnit: .gram,
                supplierName: "八百屋", packQuantity: nil, packUnit: nil, isStaple: false
            ),
            IngredientSeed(
                name: "鶏もも肉", aliases: ["とりもも肉"], defaultUnit: .gram,
                supplierName: "業務用食材店", packQuantity: 1000, packUnit: .gram, isStaple: false
            ),
            IngredientSeed(
                name: "卵", aliases: ["たまご", "玉子"], defaultUnit: .piece,
                supplierName: "スーパー", packQuantity: 10, packUnit: .piece, isStaple: false
            ),
            IngredientSeed(
                name: "だし汁", aliases: ["出汁"], defaultUnit: .milliliter,
                supplierName: "業務用食材店", packQuantity: nil, packUnit: nil, isStaple: false
            ),
            IngredientSeed(
                name: "醤油", aliases: ["しょうゆ"], defaultUnit: .milliliter,
                supplierName: "スーパー", packQuantity: nil, packUnit: nil, isStaple: true
            ),
            IngredientSeed(
                name: "みりん", aliases: ["味醂"], defaultUnit: .milliliter,
                supplierName: "スーパー", packQuantity: nil, packUnit: nil, isStaple: true
            ),
            IngredientSeed(
                name: "塩", aliases: ["しお"], defaultUnit: .gram,
                supplierName: "スーパー", packQuantity: nil, packUnit: nil, isStaple: true
            ),
            IngredientSeed(
                name: "サラダ油", aliases: ["油"], defaultUnit: .milliliter,
                supplierName: "スーパー", packQuantity: nil, packUnit: nil, isStaple: true
            )
        ]
    }

    static func supportingIngredientSeeds() -> [IngredientSeed] {
        [
            IngredientSeed(
                name: "油揚げ", aliases: ["うすあげ"], defaultUnit: .sheet,
                supplierName: "スーパー", packQuantity: nil, packUnit: nil, isStaple: false
            ),
            IngredientSeed(
                name: "豚バラ肉", aliases: ["豚肉"], defaultUnit: .gram,
                supplierName: "業務用食材店", packQuantity: 500, packUnit: .gram, isStaple: false
            ),
            IngredientSeed(
                name: "味噌", aliases: ["みそ"], defaultUnit: .gram,
                supplierName: "スーパー", packQuantity: nil, packUnit: nil, isStaple: true
            ),
            IngredientSeed(
                name: "片栗粉", aliases: ["かたくり粉"], defaultUnit: .gram,
                supplierName: "スーパー", packQuantity: nil, packUnit: nil, isStaple: true
            ),
            IngredientSeed(
                name: "砂糖", aliases: ["さとう"], defaultUnit: .gram,
                supplierName: "スーパー", packQuantity: nil, packUnit: nil, isStaple: true
            ),
            IngredientSeed(
                name: "長ねぎ", aliases: ["ねぎ", "白ねぎ"], defaultUnit: .stick,
                supplierName: "八百屋", packQuantity: nil, packUnit: nil, isStaple: false
            )
        ]
    }

    @MainActor
    static func seedRecipes(
        repository: KitchenRepository,
        categories: [String: CategoryEntity],
        ingredients: [String: IngredientEntity]
    ) throws -> [String: RecipeEntity] {
        var existingByName = Dictionary(
            uniqueKeysWithValues: try repository.fetchRecipes(includeArchived: true).map { ($0.name, $0) }
        )

        for seed in sampleRecipeSeeds() where existingByName[seed.name] == nil {
            let ingredientDrafts: [RecipeIngredientDraft] = seed.ingredients.compactMap { row in
                guard let ingredient = ingredients[row.ingredientName] else { return nil }
                return RecipeIngredientDraft(
                    ingredientID: ingredient.id,
                    amountKind: row.amountKind,
                    quantity: row.quantity,
                    unit: row.unit,
                    qualitative: row.qualitative,
                    note: row.note
                )
            }
            let stepDrafts = seed.steps.map { RecipeStepDraft(text: $0) }
            let draft = RecipeDraft(
                name: seed.name,
                categoryID: categories[seed.categoryName]?.id,
                baseQuantity: seed.baseQuantity,
                baseUnit: seed.baseUnit,
                notes: seed.notes,
                ingredients: ingredientDrafts,
                steps: stepDrafts
            )
            existingByName[seed.name] = try repository.saveRecipe(draft: draft)
        }

        return existingByName
    }

    @MainActor
    static func seedTodayMenuPlan(
        repository: KitchenRepository,
        referenceDate: BusinessDate,
        recipes: [String: RecipeEntity]
    ) throws {
        let plan = try repository.fetchOrCreateMenuPlan(for: referenceDate)
        guard plan.items.isEmpty else {
            return
        }

        let starterNames = ["ひじき煮", "鶏の唐揚げ弁当", "だし巻き玉子"]
        for name in starterNames {
            guard let recipe = recipes[name] else { continue }
            try repository.addRecipe(
                recipe,
                to: plan,
                targetQuantity: recipe.baseQuantity,
                targetUnit: recipe.baseUnit,
                duplicateMode: .incrementExisting
            )
        }
    }

    static func sampleRecipeSeeds() -> [RecipeSeed] {
        simmeredRecipeSeeds() + bentoAndSoupRecipeSeeds()
    }

    static func simmeredRecipeSeeds() -> [RecipeSeed] {
        [
            RecipeSeed(
                name: "ひじき煮",
                categoryName: "副菜",
                baseQuantity: 1,
                baseUnit: .kilogram,
                notes: "冷ます工程で味がよく染み込みます。常備惣菜の定番。",
                ingredients: [
                    .quantified("乾燥ひじき", 80, .gram, note: "水で戻す"),
                    .quantified("にんじん", 150, .gram, note: "細切り"),
                    .quantified("油揚げ", 2, .sheet, note: "油抜きして細切り"),
                    .quantified("だし汁", 400, .milliliter),
                    .quantified("醤油", 3, .tablespoon),
                    .quantified("みりん", 3, .tablespoon),
                    .quantified("砂糖", 20, .gram),
                    .quantified("サラダ油", 1, .tablespoon)
                ],
                steps: [
                    "乾燥ひじきをたっぷりの水で戻し、水気をよく切る。",
                    "鍋にサラダ油を熱し、にんじん・ひじき・油揚げの順に炒める。",
                    "だし汁と調味料を加え、汁気がほぼなくなるまで中火で煮含める。"
                ]
            ),
            RecipeSeed(
                name: "根菜の煮物",
                categoryName: "惣菜",
                baseQuantity: 1,
                baseUnit: .kilogram,
                notes: "落とし蓋をして煮崩れを防ぎます。",
                ingredients: [
                    .quantified("大根", 400, .gram, note: "乱切り"),
                    .quantified("にんじん", 200, .gram, note: "乱切り"),
                    .quantified("ごぼう", 200, .gram, note: "水にさらす"),
                    .quantified("だし汁", 500, .milliliter),
                    .quantified("醤油", 3, .tablespoon),
                    .quantified("みりん", 2, .tablespoon),
                    .quantified("砂糖", 15, .gram)
                ],
                steps: [
                    "根菜をひと口大の乱切りにし、ごぼうはアク抜きする。",
                    "鍋にだし汁と根菜を入れ、沸騰したらアクを取る。",
                    "調味料を加えて落とし蓋をし、竹串がすっと通るまで弱めの中火で煮る。"
                ]
            )
        ]
    }

    static func bentoAndSoupRecipeSeeds() -> [RecipeSeed] {
        [
            RecipeSeed(
                name: "鶏の唐揚げ弁当",
                categoryName: "弁当",
                baseQuantity: 10,
                baseUnit: .serving,
                notes: "二度揚げで冷めてもサクッと仕上がります。",
                ingredients: [
                    .quantified("鶏もも肉", 1200, .gram, note: "ひと口大"),
                    .quantified("醤油", 4, .tablespoon),
                    .quantified("みりん", 2, .tablespoon),
                    .qualitative("塩", .aLittle, note: "下味用"),
                    .quantified("片栗粉", 150, .gram),
                    .quantified("サラダ油", 500, .milliliter, note: "揚げ油")
                ],
                steps: [
                    "鶏もも肉に醤油・みりん・塩を揉み込み、20分ほど置く。",
                    "片栗粉をまんべんなくまぶし、170度の油で3分揚げる。",
                    "一度引き上げて休ませ、180度で1分ほど二度揚げして油を切る。"
                ]
            ),
            RecipeSeed(
                name: "だし巻き玉子",
                categoryName: "副菜",
                baseQuantity: 5,
                baseUnit: .stick,
                notes: "1本あたり卵3個目安。巻きすで形を整えると綺麗に切れます。",
                ingredients: [
                    .quantified("卵", 15, .piece),
                    .quantified("だし汁", 250, .milliliter),
                    .quantified("みりん", 2, .tablespoon),
                    .quantified("醤油", 1, .teaspoon),
                    .qualitative("塩", .aLittle),
                    .quantified("サラダ油", 2, .tablespoon)
                ],
                steps: [
                    "卵を溶きほぐし、だし汁・みりん・醤油・塩を加えて混ぜる。",
                    "玉子焼き器に油を薄く引き、数回に分けて流し入れながら巻き上げる。",
                    "焼き上がったら巻きすで軽く押さえて形を整える。"
                ]
            ),
            RecipeSeed(
                name: "具だくさん豚汁",
                categoryName: "汁物",
                baseQuantity: 2,
                baseUnit: .liter,
                notes: "味噌は火を止めてから溶き入れ、香りを残します。",
                ingredients: [
                    .quantified("豚バラ肉", 300, .gram),
                    .quantified("大根", 300, .gram, note: "いちょう切り"),
                    .quantified("にんじん", 150, .gram, note: "いちょう切り"),
                    .quantified("ごぼう", 150, .gram, note: "ささがき"),
                    .quantified("長ねぎ", 1, .stick, note: "小口切り"),
                    .quantified("だし汁", 1500, .milliliter),
                    .quantified("味噌", 120, .gram),
                    .quantified("サラダ油", 1, .tablespoon)
                ],
                steps: [
                    "鍋に油を熱し、豚バラ肉と根菜類を軽く炒める。",
                    "だし汁を加えて沸騰させ、アクを取りながら具材が柔らかくなるまで煮る。",
                    "火を弱めて味噌を溶き入れ、仕上げに長ねぎを散らす。"
                ]
            )
        ]
    }
}
