# Plan 0053 (plans/0053-sector-results-fewer-jobs.md, GitHub #85): how long stages 2 and 3 of a sector run take, simulated from the machine
# speeds that stage 1 measured, and the speed classes of those machines. The functions are pure: the committed table of stage 1
# (plans/sector_one_detector_jobs.csv) and the job list arrive as arguments, nothing here reads a file or CONFIG, and the random draws are
# seeded and leave the caller's random state as it was. scripts/sector_time_estimate.R reads the files and writes the two tables.
#
# The method (kept from the scratch simulation that made the figures of plans/0053): a stage is run in starts of at most `parallel` runner
# jobs, each with at most `per_job` units; each job draws the speed of one full shard of stage 1 (its setup seconds and its seconds for
# one unit after the setup) and keeps it; no unit starts once the stop time has passed, and the units left over are run again in further
# starts; a start lasts as long as its slowest job, plus the start-up. It leaves out pauses between starts and any failed unit.

SECTOR_SPEED_CLASSES <- c("fast", "middle", "slow")

# One row per FULL shard of stage 1 (n_stars equal to the shard size; the last shard of a detector is shorter and not typical): its setup
# seconds, its rest (the job seconds without the setup, that is the time of one unit) and its search seconds.
sector_time_pool <- function(jobs, shard_size) {
  need <- c("n_stars", "search_seconds", "setup_seconds", "job_seconds")
  absent <- setdiff(need, names(jobs))
  if (length(absent) > 0L) {
    cli::cli_abort("The table of stage 1 lacks the column{?s} {.field {absent}}.")
  }
  if (!is.numeric(shard_size) || length(shard_size) != 1L || is.na(shard_size) || shard_size < 1) {
    cli::cli_abort("The {.arg shard_size} must be one number of at least 1.")
  }
  full <- jobs[!is.na(jobs$n_stars) & jobs$n_stars == shard_size, , drop = FALSE]
  pool <- data.frame(setup_seconds = full$setup_seconds, rest_seconds = full$job_seconds - full$setup_seconds,
                     search_seconds = full$search_seconds, stringsAsFactors = FALSE)
  if (nrow(pool) == 0L || anyNA(pool)) {
    cli::cli_abort("The table of stage 1 holds no full shard, or a full shard with a missing time; the speeds cannot be read.")
  }
  if (any(pool$rest_seconds <= 0)) {
    cli::cli_abort("A full shard of stage 1 has a job time that is not longer than its setup.")
  }
  pool
}

# The class of each search time: fast under the first limit, slow over the second, middle from the first limit to the second, both included.
sector_speed_class <- function(search_seconds, limits) {
  if (!is.numeric(limits) || length(limits) != 2L || anyNA(limits) || limits[1L] >= limits[2L]) {
    cli::cli_abort("The {.arg limits} must be two increasing numbers of seconds.")
  }
  factor(ifelse(search_seconds < limits[1L], "fast", ifelse(search_seconds > limits[2L], "slow", "middle")), levels = SECTOR_SPEED_CLASSES)
}

# One row per speed class: the number of full shards, the median setup seconds, the median rest (the seconds of one unit after the setup)
# and, for each number of units in `units`, the hours of a runner job of that many units: (setup + units * rest) / 3600. A class with no
# shard is listed with zero shards and missing times.
sector_speed_classes <- function(jobs, shard_size, limits, units) {
  pool <- sector_time_pool(jobs, shard_size)
  if (!is.numeric(units) || length(units) < 1L || anyNA(units) || any(units < 1)) {
    cli::cli_abort("The {.arg units} must be numbers of units of at least 1.")
  }
  class <- sector_speed_class(pool$search_seconds, limits)
  med <- function(x) if (length(x) == 0L) NA_real_ else stats::median(x)
  out <- data.frame(class = SECTOR_SPEED_CLASSES, n_shards = as.integer(table(class)),
                    setup_seconds = vapply(SECTOR_SPEED_CLASSES, function(k) med(pool$setup_seconds[class == k]), numeric(1), USE.NAMES = FALSE),
                    rest_seconds = vapply(SECTOR_SPEED_CLASSES, function(k) med(pool$rest_seconds[class == k]), numeric(1), USE.NAMES = FALSE),
                    stringsAsFactors = FALSE)
  for (s in units) {
    out[[paste0("hours_", s, "_units")]] <- (out$setup_seconds + s * out$rest_seconds) / 3600
  }
  out
}

# The start-up of a runner job without the queue: the median of the restore and build seconds.
sector_time_startup <- function(jobs) {
  absent <- setdiff(c("restore_seconds", "build_seconds"), names(jobs))
  if (length(absent) > 0L) {
    cli::cli_abort("The table of stage 1 lacks the column{?s} {.field {absent}}.")
  }
  s <- jobs$restore_seconds + jobs$build_seconds
  if (all(is.na(s))) {
    cli::cli_abort("No job of stage 1 has a restore and a build time; the start-up cannot be read.")
  }
  stats::median(s, na.rm = TRUE)
}

# The units of each stage in the order of `stages`: the number of rows of the job list (R/sector_jobs.R) in each.
sector_stage_units <- function(job_list, stages) {
  as.integer(table(factor(job_list$stage, levels = stages)))
}

# One stage, simulated once: c(hours, starts). `units` units are run in starts of at most `parallel` runner jobs of `per_job` units; a job
# draws one machine of the pool (`setup`, `rest`: seconds) and its unit k starts at setup + k * rest, no unit starting after `stop_seconds`
# (the first unit always starts). A start lasts `startup_seconds` plus its slowest job; units not run are run in the next start.
sector_time_stage <- function(units, per_job, parallel, setup, rest, stop_seconds, startup_seconds) {
  hours <- 0
  starts <- 0
  while (units > 0) {
    m <- min(units, per_job * parallel)
    n_jobs <- ceiling(m / per_job)
    per <- rep(per_job, n_jobs)
    per[n_jobs] <- m - per_job * (n_jobs - 1)
    i <- sample.int(length(setup), n_jobs, replace = TRUE)
    can <- pmax(1, floor((stop_seconds - setup[i]) / rest[i]) + 1)
    done <- pmin(per, can)
    hours <- hours + (startup_seconds + max(setup[i] + done * rest[i])) / 3600
    starts <- starts + 1
    units <- units - sum(done)
  }
  c(hours = hours, starts = starts)
}

# The simulated hours for each pair of jobs at a time and units per job (jobs first, as in the order of the arguments): the 5, 50 and 95
# percent quantiles of the hours of stages 2 and 3 together, the median hours of stage 2 alone and the median number of starts of both.
# `units_by_stage` is the units of stage 2 and of stage 3. `draws` simulations of both stages for each pair, from one seeded stream that
# leaves the caller's random state unchanged.
sector_time_table <- function(pool, units_by_stage, parallel, per_job, stop_seconds, startup_seconds, seed, draws) {
  if (!is.data.frame(pool) || nrow(pool) == 0L || !all(c("setup_seconds", "rest_seconds") %in% names(pool)) ||
      anyNA(pool$setup_seconds) || anyNA(pool$rest_seconds) || any(pool$rest_seconds <= 0)) {
    cli::cli_abort("The {.arg pool} must hold at least one machine, with setup seconds and a positive rest in seconds.")
  }
  if (!is.numeric(units_by_stage) || length(units_by_stage) != 2L || anyNA(units_by_stage) || any(units_by_stage < 1)) {
    cli::cli_abort("The {.arg units_by_stage} must be the units of stage 2 and of stage 3: two numbers of at least 1.")
  }
  if (!is.numeric(parallel) || length(parallel) < 1L || anyNA(parallel) || any(parallel < 1) ||
      !is.numeric(per_job) || length(per_job) < 1L || anyNA(per_job) || any(per_job < 1)) {
    cli::cli_abort("The {.arg parallel} and {.arg per_job} must be numbers of at least 1.")
  }
  if (!is.numeric(draws) || length(draws) != 1L || is.na(draws) || draws < 1 || !is.numeric(seed) || length(seed) != 1L || is.na(seed)) {
    cli::cli_abort("The {.arg draws} must be one number of at least 1 and the {.arg seed} one number.")
  }
  if (!is.numeric(stop_seconds) || length(stop_seconds) != 1L || is.na(stop_seconds) ||
      !is.numeric(startup_seconds) || length(startup_seconds) != 1L || is.na(startup_seconds)) {
    cli::cli_abort("The {.arg stop_seconds} and {.arg startup_seconds} must be one number each.")
  }
  rows <- withr::with_seed(seed, {
    out <- list()
    for (p in parallel) {
      for (s in per_job) {
        r <- replicate(draws, {
          a <- sector_time_stage(units_by_stage[1L], s, p, pool$setup_seconds, pool$rest_seconds, stop_seconds, startup_seconds)
          b <- sector_time_stage(units_by_stage[2L], s, p, pool$setup_seconds, pool$rest_seconds, stop_seconds, startup_seconds)
          c(a[["hours"]], a[["hours"]] + b[["hours"]], a[["starts"]] + b[["starts"]])
        })
        q <- unname(stats::quantile(r[2L, ], c(0.05, 0.5, 0.95)))
        out[[length(out) + 1L]] <- data.frame(jobs_at_a_time = p, units_per_job = s, hours_p05 = q[1L], hours_p50 = q[2L], hours_p95 = q[3L],
                                              stage2_hours_p50 = stats::median(r[1L, ]), starts_p50 = stats::median(r[3L, ]))
      }
    }
    out
  }, .rng_kind = "Mersenne-Twister", .rng_normal_kind = "Inversion", .rng_sample_kind = "Rejection")
  do.call(rbind, rows)
}

# Both committed tables from the table of stage 1, the selection table and the settings (`cfg`: CONFIG_SECTOR, passed in): list(estimate,
# speeds), the hours rounded to 2 decimals. The units of the stages come from the job list, the stop from the job limit, the start-up from
# the median restore and build seconds of stage 1.
sector_time_estimate <- function(jobs, selection, shard_size, cfg) {
  pool <- sector_time_pool(jobs, shard_size)
  job_list <- sector_job_list(selection, shard_size, cfg$sector_matrix_max_jobs, cfg$sector_stage_keys)
  units <- sector_stage_units(job_list, cfg$sector_stage_keys)
  estimate <- sector_time_table(pool, units[2:3], cfg$sector_time_jobs_at_a_time, cfg$sector_time_units_per_job,
                                cfg$sector_unit_stop_minutes * 60, sector_time_startup(jobs), cfg$sector_time_seed, cfg$sector_time_draws)
  speeds <- sector_speed_classes(jobs, shard_size, cfg$sector_time_class_limits_s, cfg$sector_time_class_units)
  hours <- grep("hours", names(estimate), value = TRUE)
  estimate[hours] <- lapply(estimate[hours], round, digits = 2)
  hours <- grep("^hours_", names(speeds), value = TRUE)
  speeds[hours] <- lapply(speeds[hours], round, digits = 2)
  list(estimate = estimate, speeds = speeds)
}

# TRUE when two tables hold the same columns and values: the same names, the same number of rows, numbers equal to within 1e-9, the rest
# equal as text.
sector_time_same <- function(a, b) {
  if (!is.data.frame(a) || !is.data.frame(b) || !identical(names(a), names(b)) || nrow(a) != nrow(b)) {
    return(FALSE)
  }
  same <- vapply(names(a), function(k) {
    if (is.numeric(a[[k]]) && is.numeric(b[[k]])) {
      identical(is.na(a[[k]]), is.na(b[[k]])) && all(abs(a[[k]] - b[[k]]) <= 1e-9, na.rm = TRUE)
    } else {
      identical(as.character(a[[k]]), as.character(b[[k]]))
    }
  }, logical(1))
  all(same)
}
