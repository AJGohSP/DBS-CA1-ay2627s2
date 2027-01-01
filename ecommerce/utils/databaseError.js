const statusByCode = {
  P1001: 400,  // Invalid argument
  P1002: 404,  // Resource not found
  P1003: 403,  // Forbidden
  P1004: 409,  // Conflict
  P1005: 422   // Business eligibility failure
};

const dataErrorCodes = ["22P02", "22003", "22007", "22008"];

const resolveDatabaseError = (err) => {
  const status = statusByCode[err.code];

  if (status) {
    return {
      status,
      body: {
        success: false,
        code: err.code,
        message: err.message
      }
    };
  }

  if (dataErrorCodes.includes(err.code)) {
    return {
      status: 400,
      body: {
        success: false,
        code: err.code,
        message: "Invalid request parameter."
      }
    };
  }

  console.error(err);

  return {
    status: 500,
    body: {
      success: false,
      message: "Server error."
    }
  };
};

module.exports = { resolveDatabaseError };
