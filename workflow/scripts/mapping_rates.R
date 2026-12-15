# redirect R output to log
log <- file(snakemake@log[[1]], open = "wt")
sink(log, type = "output")
sink(log, type = "message")

library(tidyverse)
library(cowplot)

# get snakemake variables
# all Salmon logs (snakemake@input[[1]] would be the first one only)
files <- unlist(snakemake@input)

# create df for storing mapping rates
df <- as.data.frame(matrix(ncol = 2, nrow = 0))
names(df) <- c("sample", "mapping_rate")

# get sample name and mapping rates from log files
counter <- 1
for (x in files) {
  # get sample name from log: results/salmon/{sample}/logs/salmon_quant.log
  sample <- basename(dirname(dirname(x)))

  # get mapping rate from log
  rate <- system(
    paste0(
      'grep "mapping rate: " ',
      x,
      " | awk -F ' ' '{print $NF}' | sed 's/%//'"
    ),
    intern = TRUE
  )

  # add to df
  df[counter, "sample"] <- sample
  df[counter, "mapping_rate"] <- rate

  counter <- counter + 1
}

# round values to 1 decimal
df$mapping_rate <- as.numeric(df$mapping_rate)
df$mapping_rate <- round(df$mapping_rate, digits = 1)

# create plot
p <- ggplot(df, aes(x = sample, y = mapping_rate)) +
  geom_bar(stat = "identity", fill = "aquamarine4", colour = "black") +
  theme_cowplot(16) +
  scale_y_continuous(limits = c(0, 100)) +
  scale_x_discrete(guide = guide_axis(angle = 45)) +
  ylab("Mapping rate (%)") +
  xlab(NULL)

# save plot
ggsave(snakemake@output[[1]], p)

# save mapping rates to csv
write_csv(df, snakemake@output[["csv"]])
