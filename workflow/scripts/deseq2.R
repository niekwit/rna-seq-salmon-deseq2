# redirect R output to log
log <- file(snakemake@log[[1]], open = "wt")
sink(log, type = "output")
sink(log, type = "message")

# load packages
library(tidyverse)
library(DESeq2)
library(GenomicFeatures)
library(tximport)
library(rtracklayer)

# load snakemake variables
files <- snakemake@input[["salmon"]]
genome <- snakemake@params[["genome"]]
gtf <- snakemake@input[["gtf"]]

# Load experiment information
samples <- read.csv("config/samples.csv", header = TRUE)
genotypes <- unique(samples$genotype)
treatments <- unique(samples$treatment)
design <- snakemake@params[["design"]]
level <- snakemake@wildcards[["level"]] # "gene" or "transcript"

# Name of the feature id column, and its counterpart used for annotation joins
id_col <- if (level == "transcript") {
  "ensembl_transcript_id"
} else {
  "ensembl_gene_id"
}

if (length(genotypes) > 1 & length(treatments) > 1) {
  samples$comb <- paste0(samples$genotype, "_", samples$treatment)
} else if (length(genotypes) > 1 & length(treatments) == 1) {
  samples$comb <- samples$genotype
} else if (length(genotypes) == 1 & length(treatments) > 1) {
  samples$comb <- samples$treatment
} else {
  stop(
    "Error: Not enough genotypes or treatments for differential expression analysis"
  )
}

# Check if batch column exists
if ("batch" %in% colnames(samples)) {
  batches <- unique(samples$batch)
  samples$batch <- as.factor(samples$batch)
} else {
  # Add batch column with just one batch
  samples$batch <- as.factor("1")
  batches <- 1
}

# Create txdb from GTF
txdb <- makeTxDbFromGFF(gtf)

# Create transcript to gene file
k <- keys(txdb, keytype = "TXNAME")
tx2gene <- AnnotationDbi::select(txdb, k, "GENEID", "TXNAME")

# Gene annotation info
db <- rtracklayer::import(gtf)
gene.info <- data.frame(
  ensembl_gene_id = db$gene_id,
  external_gene_name = db$gene_name
) %>%
  filter(!duplicated(ensembl_gene_id))

# Transcript annotation info (transcript -> gene -> gene name),
# used to annotate results with gene names when level is "transcript"
tx2gene.info <- tx2gene %>%
  dplyr::rename(ensembl_transcript_id = TXNAME, ensembl_gene_id = GENEID) %>%
  left_join(gene.info, by = "ensembl_gene_id")

# Read Salmon quant.sf files
# txOut = TRUE keeps counts at transcript level instead of summarising to genes
txi <- tximport(
  files,
  type = "salmon",
  tx2gene = tx2gene,
  txOut = level == "transcript"
)

# Create DESeqDataSet
if (str_length(design) == 0) {
  if (length(batches) == 1) {
    print("Not including batch factor in DESeq2 design...")
    dds <- DESeqDataSetFromTximport(txi, colData = samples, design = ~comb)
  } else {
    print("Including batch factor in DESeq2 design...")
    dds <- DESeqDataSetFromTximport(
      txi,
      colData = samples,
      design = ~ batch + comb
    )
  }
} else {
  print(paste0("Using custom DESeq2 design: ", design, "..."))
  dds <- DESeqDataSetFromTximport(
    txi,
    colData = samples,
    design = as.formula(design)
  )
}

# Save dds to file (input for other scripts)
save(dds, file = snakemake@output[["rdata"]])

# Variance-stabilised counts for the interactive report's sample QC (PCA and
# sample distances). blind = TRUE, as for QC. vst() estimates dispersions on
# a subset of 1000 rows; small data sets (e.g. .test) have too few, so fall
# back to transforming all rows.
print("Saving variance-stabilised counts...")
vsd <- tryCatch(
  vst(dds, blind = TRUE),
  error = function(e) {
    print(paste0("vst() failed (", conditionMessage(e), "), using all rows..."))
    varianceStabilizingTransformation(dds, blind = TRUE)
  }
)
vst_df <- as.data.frame(assay(vsd))
colnames(vst_df) <- dds$sample
vst_df <- vst_df %>%
  mutate(!!id_col := rownames(vsd), .before = 1)
write_csv(vst_df, snakemake@output[["vst"]]) # gzipped: file name ends in .gz

# Load reference samples
references <- unique(samples[samples$reference == "yes", ]$comb)

# List to store data from each contrast
resList <- list()

# For each reference sample, perform pairwise
# comparisons with all the other samples
for (r in seq_along(references)) {
  cat(paste0(
    "Setting reference level: ",
    references[r],
    " (",
    r,
    "/",
    length(references),
    ")\n"
  ))

  # Copy dds
  dds_relevel <- dds

  # For each reference sample, set it as reference in dds
  dds_relevel$comb <- relevel(dds$comb, ref = references[r])

  # Differential expression analysis
  dds_relevel <- DESeq(dds_relevel)

  # Get comparisons
  comparisons <- resultsNames(dds_relevel)
  comparisons <- strsplit(comparisons, " ")
  comparisons[1] <- NULL

  # Create df for each comparison
  for (c in seq_along(comparisons)) {
    comparison <- comparisons[[c]]
    comparison <- str_replace(comparison, "comb_", "") # Get name
    print(paste0(
      "Specifiying contrast: ",
      comparison,
      " (",
      c,
      "/",
      length(comparisons),
      ")"
    ))

    res <- results(dds_relevel, name = comparisons[[c]])
    df <- as.data.frame(res) %>%
      mutate(!!id_col := res@rownames, .before = 1)

    # Annotate df
    if (level == "transcript") {
      df <- left_join(df, tx2gene.info, by = "ensembl_transcript_id") %>%
        relocate(
          ensembl_gene_id,
          external_gene_name,
          .after = ensembl_transcript_id
        )
    } else {
      df <- left_join(df, gene.info, by = "ensembl_gene_id") %>%
        relocate(external_gene_name, .after = ensembl_gene_id)
    }

    # Remove genes with baseMean zero
    df <- df[df$baseMean != 0, ]

    # Add normalised read counts for each sample to df
    temp <- as.data.frame(counts(dds_relevel, normalized = TRUE))
    temp[[id_col]] <- row.names(temp)
    names(temp)[
      1:length(dds_relevel@colData@listData$sample)
    ] <- dds_relevel@colData@listData$sample

    # Remove columns that are not part of the current comparison
    comparison_groups <- str_split(comparison, "_vs_")[[1]]
    temp <- temp %>%
      dplyr::select(
        all_of(id_col),
        all_of(samples[samples$comb %in% comparison_groups, ]$sample)
      )

    df <- left_join(df, temp, by = id_col)

    # Order data for padj
    df <- df[order(df$padj), ]

    # Move contrast to first column in df
    df <- df %>%
      mutate(contrast_name = comparison, .before = 1)

    # Save df to resList
    resList[[(length(resList) + 1)]] <- df
  }
}

# Get contrast names from each df in list
names <- lapply(resList, function(x) unique(x$contrast_name))

# Name data frames in list
names(resList) <- names

# Write each df to separate csv file
for (i in seq(resList)) {
  write_csv(
    resList[[i]],
    paste0("results/deseq2/", level, "/", names(resList)[i], ".csv")
  )
}
