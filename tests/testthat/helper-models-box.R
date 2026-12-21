# Helpers of the third slice of the Models page (plans/0048-models-box-search-slice.md): the box search and its period grid.

box_sub <- function() models_sub(models_fix_models(), "box_search")
box_cfg <- function() models_sub_cfg(CONFIG_MODELS, "box_search")
box_fix_config <- function() c(prep_fix_config(), list(PERIOD_GRID_RULE = PERIOD_GRID_RULE))

# A scratch project folder like prep_fix_root(), with the box model's tables as well.
box_fix_root <- function(env = parent.frame()) {
  root <- prep_fix_root(env)
  for (f in unlist(box_cfg()$tables)) {
    dir.create(file.path(root, dirname(f)), recursive = TRUE, showWarnings = FALSE)
    file.copy(file.path(project_root, f), file.path(root, f), overwrite = TRUE)
  }
  root
}

box_values_of <- function(config = box_fix_config(), root = project_root, m = models_fix_models()) {
  models_box_values(m, "box_search", config, CONFIG_MODELS, root = root)
}

box_problems <- function(sub = box_sub(), config = box_fix_config(), root = project_root, fenv = globalenv()) {
  models_box_registry_problems(sub, config, box_cfg(), CONFIG_MODELS, root = root, fenv = fenv)
}

# The saved articles of the second model are compared in test-models-guard-prep.R; the box model's own articles are compared by id here.
box_ids <- function() vapply(box_sub()$questions, function(q) q$id, character(1))
